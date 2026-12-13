import { Router } from 'express';
import { ApiError, conflict, id, missing } from '../../errors.js';
import { one, secondsFromNowSql, sql, transaction } from '../../db/index.js';
import { photo, receivePhoto, sendPhoto } from '../../photos.js';
import { addDays, addMonths, nextBillingPeriods, validDate } from '../booking/calendar.js';
import { notify } from '../notifications/routes.js';
import { lateFee } from './lateFee.js';
import { canRequestExtension, decideExtension, validateExtension } from './extension.js';
import { generateCode, validatePaymentMethod } from './paymentCode.js';
import { BILLING_REMINDER_LEAD_DAYS, billingReminders } from './reminders.js';

const extensionStatus = `CASE e.status WHEN 'menunggu' THEN 'pending'
  WHEN 'disetujui' THEN 'approved' WHEN 'ditolak' THEN 'rejected'
  WHEN 'dibatalkan' THEN 'cancelled' END`;
const extensionFields = `SELECT e.id,e.jatuh_tempo_lama AS previous_due_on,e.jatuh_tempo_diminta AS requested_due_on,
  e.alasan AS reason,${extensionStatus} AS status,e.catatan_keputusan AS decision_note,e.created_at
  FROM perpanjangan_tagihan e`;

const activePaymentCode = "c.status='aktif' AND c.kedaluwarsa_at>UTC_TIMESTAMP(3)";
const paymentCodeFields = `SELECT c.id,IF(c.metode='transfer_bank','bank_transfer','ewallet') AS method,
  c.kode AS code,c.jumlah AS amount,c.kedaluwarsa_at AS expires_at,
  GREATEST(0,TIMESTAMPDIFF(SECOND,UTC_TIMESTAMP(3),c.kedaluwarsa_at)) AS seconds_left,
  CASE WHEN ${activePaymentCode} THEN 'active' WHEN c.status IN ('aktif','kedaluwarsa') THEN 'expired'
    WHEN c.status='terpakai' THEN 'used' ELSE 'cancelled' END AS status,
  (${activePaymentCode} AND c.jumlah<>?) AS amount_changed,c.created_at FROM kode_pembayaran c`;

const minutesFromNowSql = 'CAST(TIMESTAMPADD(MINUTE,CAST(? AS SIGNED),UTC_TIMESTAMP(3)) AS DATETIME(3))';

const fields = (extra = '') => `SELECT i.id,i.booking_id,i.periode AS starts_on,
  COALESCE(i.periode_selesai,DATE_ADD(i.periode,INTERVAL 1 MONTH)) AS ends_on,
  i.jatuh_tempo AS due_on,i.jumlah AS amount,i.tgl_lunas AS paid_at,p.nama AS property_name,
  i.denda AS late_fee,i.hari_terlambat AS late_days,(i.jumlah+i.denda) AS total_due,
  p.bank,p.nomor_rekening AS account_number,p.nama_pemilik AS owner_name,r.nomor AS room_type,
  q.id AS proof_id,q.path AS proof_name,q.catatan_penolakan AS proof_reason,q.updated_at AS submitted_at,
  CASE WHEN q.id IS NULL THEN NULL WHEN i.status='menunggu_verifikasi' THEN 'pending'
    WHEN i.status='lunas' THEN 'accepted' WHEN i.status='ditolak' THEN 'rejected' END AS proof_status,
  CASE WHEN i.status='lunas' THEN 'paid' WHEN i.status='menunggu_verifikasi' THEN 'verifying'
    WHEN i.jatuh_tempo<? THEN 'overdue' ELSE 'unpaid' END AS status${extra}
  FROM tagihan i JOIN booking b ON b.id=i.booking_id JOIN kamar r ON r.id=b.kamar_id JOIN kos p ON p.id=r.kos_id
  LEFT JOIN bukti_pembayaran q ON q.tagihan_id=i.id `;

async function billFor(db, billId, userId, lock = false) {
  const bill = await one(db, "SELECT i.id,i.status,i.jatuh_tempo,i.jumlah,i.denda,i.hari_terlambat FROM tagihan i JOIN booking b ON b.id=i.booking_id WHERE i.id=? AND b.user_id=? AND (b.status<>'dibatalkan' OR i.status='lunas')" +
    (lock ? ' FOR UPDATE' : ''), [billId, userId]);
  if (!bill) throw missing('Tagihan tidak ditemukan.');
  return bill;
}

export function billingRoutes(db, cfg, currentDate) {
  const router = Router();
  router.get('/', async (req, res) => {
    res.json(await sql(db, fields() + "WHERE b.user_id=? AND (b.status<>'dibatalkan' OR i.status='lunas') ORDER BY i.periode DESC,i.id DESC LIMIT 150", [currentDate(), req.user.id]));
  });
  router.get('/:id', async (req, res) => {
    const row = await one(db, fields(`,i.status IN ('belum_bayar','terlambat','ditolak') AND NOT EXISTS
      (SELECT 1 FROM perpanjangan_tagihan WHERE tagihan_id=i.id AND status IN ('menunggu','disetujui')) AS can_extend,
      e.id AS extension_id,e.jatuh_tempo_diminta AS extension_requested_due_on,
      ${extensionStatus} AS extension_status,e.catatan_keputusan AS extension_decision_note,
      (SELECT kode FROM kode_pembayaran WHERE tagihan_id=i.id AND status='terpakai'
        ORDER BY id DESC LIMIT 1) AS used_payment_code`) +
      `LEFT JOIN perpanjangan_tagihan e ON e.tagihan_id=i.id
      WHERE i.id=? AND b.user_id=? AND (b.status<>'dibatalkan' OR i.status='lunas') ORDER BY e.id DESC LIMIT 1`,
      [currentDate(), id(req.params.id), req.user.id]);
    if (!row) throw missing('Tagihan tidak ditemukan.');
    row.can_extend = Boolean(row.can_extend);
    row.extension_max_days = cfg.extensionMaxDays;
    res.json(row);
  });
  router.get('/:id/quote', async (req, res) => {
    const bill = await billFor(db, id(req.params.id), req.user.id);
    if (bill.status === 'lunas') throw conflict('Tagihan sudah lunas');
    const { date } = req.query;
    const current = currentDate();
    if (!validDate(date) || date < current || date > addMonths(current, 3)) {
      throw new ApiError(400, 'VALIDATION_ERROR', 'Tanggal bayar harus dari hari ini hingga 3 bulan ke depan.');
    }
    const frozen = bill.status === 'menunggu_verifikasi';
    const fee = frozen
      ? { late_fee: bill.denda, late_days: bill.hari_terlambat, total_due: bill.jumlah + bill.denda }
      : lateFee(bill.jumlah, bill.jatuh_tempo, date, cfg);
    res.json({
      bill_id: bill.id, date, due_on: bill.jatuh_tempo, amount: bill.jumlah,
      ...fee, frozen, percent_per_day: cfg.lateFeePercentPerDay, max_percent: cfg.lateFeeMaxPercent,
    });
  });
  router.get('/:id/extensions', async (req, res) => {
    res.json(await transaction(db, async conn => {
      const bill = await billFor(conn, id(req.params.id), req.user.id, true);
      return sql(conn, extensionFields + ' WHERE e.tagihan_id=? ORDER BY e.id DESC', [bill.id]);
    }));
  });
  router.post('/:id/extensions', async (req, res) => {
    const extension = await transaction(db, async conn => {
      // Kunci tagihan agar dua permintaan tidak bisa membuat pengajuan aktif bersamaan.
      const bill = await billFor(conn, id(req.params.id), req.user.id, true);
      const { requested_due_on: requested, reason } = req.body ?? {};
      const cleanReason = validateExtension(bill.jatuh_tempo, requested, reason, bill.status, cfg);
      const existing = await one(conn, "SELECT id FROM perpanjangan_tagihan WHERE tagihan_id=? AND status IN ('menunggu','disetujui') LIMIT 1", [bill.id]);
      if (existing) throw conflict('Perpanjangan sudah diajukan atau disetujui.');
      const result = await sql(conn, `INSERT INTO perpanjangan_tagihan
        (tagihan_id,jatuh_tempo_lama,jatuh_tempo_diminta,alasan,process_after)
        VALUES (?,?,?,?,${secondsFromNowSql})`, [bill.id, bill.jatuh_tempo, requested, cleanReason, cfg.delay]);
      return one(conn, extensionFields + ' WHERE e.id=?', [result.insertId]);
    });
    res.status(201).json(extension);
  });
  router.delete('/:id/extensions/:extId', async (req, res) => {
    await transaction(db, async conn => {
      const bill = await billFor(conn, id(req.params.id), req.user.id, true);
      const extension = await one(conn, 'SELECT id,status FROM perpanjangan_tagihan WHERE id=? AND tagihan_id=?',
        [id(req.params.extId), bill.id]);
      if (!extension) throw missing('Pengajuan perpanjangan tidak ditemukan.');
      if (extension.status !== 'menunggu') throw conflict('Hanya pengajuan menunggu yang dapat dibatalkan.');
      await sql(conn, "UPDATE perpanjangan_tagihan SET status='dibatalkan',process_after=NULL WHERE id=?", [extension.id]);
    });
    res.sendStatus(204);
  });
  router.get('/:id/payment-codes', async (req, res) => {
    const codes = await transaction(db, async conn => {
      const bill = await billFor(conn, id(req.params.id), req.user.id, true);
      const total = canRequestExtension(bill.status)
        ? lateFee(bill.jumlah, bill.jatuh_tempo, currentDate(), cfg).total_due
        : bill.jumlah + bill.denda;
      return sql(conn, paymentCodeFields + ' WHERE c.tagihan_id=? ORDER BY c.id DESC', [total, bill.id]);
    });
    res.json(codes.map(code => ({ ...code, amount_changed: Boolean(code.amount_changed) })));
  });
  router.post('/:id/payment-codes', async (req, res) => {
    const code = await transaction(db, async conn => {
      const bill = await billFor(conn, id(req.params.id), req.user.id, true);
      if (!canRequestExtension(bill.status)) throw conflict('Status tagihan tidak mengizinkan pembuatan kode.');
      const method = validatePaymentMethod(req.body?.method);
      const { total_due: total } = lateFee(bill.jumlah, bill.jatuh_tempo, currentDate(), cfg);
      if (total > 4_294_967_295) throw conflict('Nominal tagihan melebihi batas kode pembayaran.');
      // Batalkan kode lama di transaksi yang sama agar selalu ada maksimal satu kode aktif.
      await sql(conn, `UPDATE kode_pembayaran SET status=IF(kedaluwarsa_at<=UTC_TIMESTAMP(3),'kedaluwarsa','dibatalkan')
        WHERE tagihan_id=? AND status='aktif'`, [bill.id]);
      for (let attempt = 1; attempt <= 5; attempt++) {
        let inserted;
        try {
          inserted = await sql(conn, `INSERT INTO kode_pembayaran (tagihan_id,metode,kode,jumlah,kedaluwarsa_at)
            VALUES (?,?,?,?,${minutesFromNowSql})`, [bill.id, method, generateCode(), total, cfg.paymentCodeTtlMinutes]);
        } catch (error) {
          if (error.code !== 'ER_DUP_ENTRY') throw error;
          continue;
        }
        return one(conn, paymentCodeFields + ' WHERE c.id=?', [total, inserted.insertId]);
      }
      throw conflict('Kode pembayaran belum dapat dibuat. Silakan coba lagi.');
    });
    res.status(201).json({ ...code, amount_changed: Boolean(code.amount_changed) });
  });
  router.delete('/:id/payment-codes/:codeId', async (req, res) => {
    await transaction(db, async conn => {
      const bill = await billFor(conn, id(req.params.id), req.user.id, true);
      const code = await one(conn, 'SELECT id FROM kode_pembayaran WHERE id=? AND tagihan_id=?',
        [id(req.params.codeId), bill.id]);
      if (!code) throw missing('Kode pembayaran tidak ditemukan.');
      const result = await sql(conn, `UPDATE kode_pembayaran SET status='dibatalkan'
        WHERE id=? AND status='aktif' AND kedaluwarsa_at>UTC_TIMESTAMP(3)`, [code.id]);
      if (!result.affectedRows) throw conflict('Hanya kode aktif yang dapat dibatalkan.');
    });
    res.sendStatus(204);
  });
  router.get('/:id/proof', async (req, res) => {
    const bill = await billFor(db, id(req.params.id), req.user.id);
    sendPhoto(res, await one(db, 'SELECT mime,photo FROM bukti_pembayaran WHERE tagihan_id=?', [bill.id]));
  });
  router.put('/:id/proof', receivePhoto, async (req, res) => {
    await transaction(db, async conn => {
      const bill = await billFor(conn, id(req.params.id), req.user.id, true);
      if (bill.status === 'lunas') throw conflict('Bukti tagihan lunas terkunci.');
      const attachment = photo(req.file, true, true);
      const proof = await one(conn, 'SELECT id,attempt FROM bukti_pembayaran WHERE tagihan_id=?', [bill.id]);
      const attempt = proof ? proof.attempt + Number(bill.status !== 'menunggu_verifikasi') : 1;
      if (proof) {
        await sql(conn, `UPDATE bukti_pembayaran SET path=?,mime=?,photo=?,attempt=?,updated_at=UTC_TIMESTAMP(3),
          catatan_penolakan=NULL,process_after=${secondsFromNowSql} WHERE id=?`,
          [attachment.name, attachment.mime, attachment.bytes, attempt, cfg.delay, proof.id]);
      } else {
        await sql(conn, `INSERT INTO bukti_pembayaran (tagihan_id,path,mime,photo,attempt,process_after)
          VALUES (?,?,?,?,?,${secondsFromNowSql})`,
          [bill.id, attachment.name, attachment.mime, attachment.bytes, attempt, cfg.delay]);
      }
      // Ganti foto saat verifikasi tanpa mengubah nominal yang sudah dibekukan.
      const fee = bill.status === 'menunggu_verifikasi'
        ? { late_fee: bill.denda, late_days: bill.hari_terlambat }
        : lateFee(bill.jumlah, bill.jatuh_tempo, currentDate(), cfg);
      await sql(conn, "UPDATE tagihan SET status='menunggu_verifikasi',denda=?,hari_terlambat=? WHERE id=?",
        [fee.late_fee, fee.late_days, bill.id]);
      await sql(conn, `UPDATE kode_pembayaran SET status='terpakai'
        WHERE tagihan_id=? AND status='aktif' AND kedaluwarsa_at>UTC_TIMESTAMP(3)`, [bill.id]);
      await notify(conn, req.user.id, 'billing', bill.id, 'Bukti pembayaran dikirim', 'Bukti transfer sedang menunggu verifikasi.');
    });
    res.sendStatus(204);
  });
  router.delete('/:id/proof', async (req, res) => {
    await transaction(db, async conn => {
      const bill = await billFor(conn, id(req.params.id), req.user.id, true);
      const proof = await one(conn, 'SELECT id FROM bukti_pembayaran WHERE tagihan_id=?', [bill.id]);
      if (!proof) return;
      if (!['menunggu_verifikasi', 'ditolak'].includes(bill.status)) throw conflict('Hanya bukti yang menunggu verifikasi atau ditolak yang dapat dihapus.');
      await sql(conn, 'DELETE FROM bukti_pembayaran WHERE id=?', [proof.id]);
      const current = currentDate();
      const fee = lateFee(bill.jumlah, bill.jatuh_tempo, current, cfg);
      await sql(conn, 'UPDATE tagihan SET status=?,denda=?,hari_terlambat=? WHERE id=?',
        [fee.late_days > 0 ? 'terlambat' : 'belum_bayar', fee.late_fee, fee.late_days, bill.id]);
    });
    res.sendStatus(204);
  });
  return router;
}

export async function ensureBills(db, booking, currentDate) {
  for (const period of nextBillingPeriods(booking.starts_on, booking.months, currentDate)) {
    await sql(db, 'INSERT INTO tagihan (booking_id,periode,periode_selesai,jatuh_tempo,jumlah) VALUES (?,?,?,?,?) ON DUPLICATE KEY UPDATE id=id',
      [booking.id, period.startsOn, period.endsOn, period.startsOn, booking.monthly_price]);
  }
}

export async function refreshBilling(db, cfg, current) {
  const bookings = await sql(db, `SELECT b.id,b.tgl_mulai AS starts_on,b.durasi_bulan AS months,
    COALESCE(m.monthly_price,r.harga) AS monthly_price FROM booking b
    JOIN kamar r ON r.id=b.kamar_id LEFT JOIN booking_modul2 m ON m.booking_id=b.id
    WHERE b.status='disetujui' AND b.tgl_selesai>?`, [current]);
  // Siapkan tagihan sebelum H-3 agar pengingat bisa membuka tagihan yang sudah ada.
  const billingThrough = addDays(current, BILLING_REMINDER_LEAD_DAYS);
  for (const booking of bookings) {
    await transaction(db, async conn => {
      // Serialize bill creation with checkout and recheck after obtaining the lock.
      const active = await one(conn,
        "SELECT id FROM booking WHERE id=? AND status='disetujui' AND tgl_selesai>? FOR UPDATE",
        [booking.id, current]);
      if (active) await ensureBills(conn, booking, billingThrough);
    });
  }
  for (const reminder of billingReminders) {
    const due = await sql(db, `SELECT i.id,b.user_id FROM tagihan i JOIN booking b ON b.id=i.booking_id
      WHERE b.status<>'dibatalkan' AND i.status IN ('belum_bayar','terlambat','ditolak') AND i.jatuh_tempo=?
      AND NOT EXISTS (SELECT 1 FROM notifications n WHERE n.user_id=b.user_id AND n.event_key=CONCAT(?,i.id))`,
      [addDays(current, reminder.dueOffset), reminder.keyPrefix]);
    for (const bill of due) {
      await notify(db, bill.user_id, 'billing', bill.id, reminder.title, reminder.message,
        reminder.keyPrefix + bill.id, { push: true });
    }
  }
  const feeBills = await sql(db, `SELECT i.id,i.jumlah,i.jatuh_tempo,i.denda,i.hari_terlambat FROM tagihan i
    JOIN booking b ON b.id=i.booking_id WHERE b.status<>'dibatalkan'
    AND i.status IN ('belum_bayar','terlambat','ditolak') AND i.jatuh_tempo<?`, [current]);
  for (const bill of feeBills) {
    const fee = lateFee(bill.jumlah, bill.jatuh_tempo, current, cfg);
    if (bill.denda === fee.late_fee && bill.hari_terlambat === fee.late_days) continue;
    // Periksa ulang status dan jatuh tempo agar hasil lama tidak menimpa pengiriman bukti.
    await sql(db, `UPDATE tagihan i JOIN booking b ON b.id=i.booking_id SET i.denda=?,i.hari_terlambat=?
      WHERE i.id=? AND b.status<>'dibatalkan' AND i.status IN ('belum_bayar','terlambat','ditolak')
      AND i.jatuh_tempo=? AND i.denda=? AND i.hari_terlambat=?`,
      [fee.late_fee, fee.late_days, bill.id, bill.jatuh_tempo, bill.denda, bill.hari_terlambat]);
  }
  await sql(db, "UPDATE kode_pembayaran SET status='kedaluwarsa' WHERE status='aktif' AND kedaluwarsa_at<=UTC_TIMESTAMP(3)");
  const users = cfg.billingSimulationUsers;
  if (!users.length) return;
  const userParameters = users.map(() => '?').join(',');
  await refreshExtensions(db, cfg, current, users, userParameters);
  const pending = await sql(db, `SELECT q.id,q.tagihan_id FROM bukti_pembayaran q JOIN tagihan i ON i.id=q.tagihan_id
    JOIN booking b ON b.id=i.booking_id WHERE b.status<>'dibatalkan' AND i.status='menunggu_verifikasi' AND q.process_after<=UTC_TIMESTAMP(3)
    AND b.user_id IN (${userParameters}) ORDER BY q.process_after,q.id LIMIT 50`, users);
  for (const candidate of pending) {
    await transaction(db, async conn => {
      const bill = await one(conn, "SELECT i.id,i.status,i.jumlah,i.jatuh_tempo,b.user_id FROM tagihan i JOIN booking b ON b.id=i.booking_id WHERE i.id=? AND b.status<>'dibatalkan' FOR UPDATE", [candidate.tagihan_id]);
      if (bill?.status !== 'menunggu_verifikasi') return;
      const proof = await one(conn, 'SELECT id,attempt FROM bukti_pembayaran WHERE id=? AND process_after<=UTC_TIMESTAMP(3) FOR UPDATE', [candidate.id]);
      if (!proof) return;
      const rejected = cfg.demo && proof.attempt === 1;
      const reason = rejected ? 'Simulasi demo: foto bukti belum dapat dibaca. Silakan unggah ulang.' : null;
      await sql(conn, 'UPDATE bukti_pembayaran SET process_after=NULL,catatan_penolakan=? WHERE id=?', [reason, proof.id]);
      await sql(conn, 'UPDATE tagihan SET status=?,tgl_lunas=? WHERE id=?', [rejected ? 'ditolak' : 'lunas', rejected ? null : current, bill.id]);
      if (rejected) {
        const fee = lateFee(bill.jumlah, bill.jatuh_tempo, current, cfg);
        await sql(conn, 'UPDATE tagihan SET denda=?,hari_terlambat=? WHERE id=?', [fee.late_fee, fee.late_days, bill.id]);
      }
      await notify(conn, bill.user_id, 'billing', bill.id, rejected ? 'Bukti perlu diunggah ulang' : 'Pembayaran lunas',
        reason ?? 'Bukti transfer telah diterima oleh simulator.', 'proof:' + proof.id + ':' + proof.attempt);
    });
  }
}

async function refreshExtensions(db, cfg, current, users, userParameters) {
  const pending = await sql(db, `SELECT e.id,e.tagihan_id,b.user_id FROM perpanjangan_tagihan e
    JOIN tagihan i ON i.id=e.tagihan_id JOIN booking b ON b.id=i.booking_id
    WHERE b.status<>'dibatalkan' AND e.status='menunggu' AND e.process_after<=UTC_TIMESTAMP(3)
    AND b.user_id IN (${userParameters}) ORDER BY e.process_after,e.id LIMIT 50`, users);
  for (const candidate of pending) {
    await transaction(db, async conn => {
      // Urutan kunci sama dengan endpoint pengajuan dan unggah bukti.
      const bill = await one(conn, `SELECT i.id,i.status,i.jumlah,i.jatuh_tempo FROM tagihan i JOIN booking b ON b.id=i.booking_id
        WHERE i.id=? AND b.user_id=? AND b.status<>'dibatalkan' FOR UPDATE`, [candidate.tagihan_id, candidate.user_id]);
      if (!bill) return;
      const extension = await one(conn, `SELECT id,jatuh_tempo_diminta FROM perpanjangan_tagihan
        WHERE id=? AND tagihan_id=? AND status='menunggu' AND process_after<=UTC_TIMESTAMP(3) FOR UPDATE`,
        [candidate.id, bill.id]);
      if (!extension) return;
      const requested = extension.jatuh_tempo_diminta;
      const result = canRequestExtension(bill.status)
        ? decideExtension(bill.jatuh_tempo, requested, cfg)
        : { status: 'ditolak', note: 'Status tagihan sudah berubah' };
      if (result.status === 'disetujui') {
        const fee = lateFee(bill.jumlah, requested, current, cfg);
        const status = bill.status === 'ditolak' ? 'ditolak' : fee.late_days > 0 ? 'terlambat' : 'belum_bayar';
        await sql(conn, 'UPDATE tagihan SET jatuh_tempo=?,denda=?,hari_terlambat=?,status=? WHERE id=?',
          [requested, fee.late_fee, fee.late_days, status, bill.id]);
      }
      await sql(conn, 'UPDATE perpanjangan_tagihan SET status=?,catatan_keputusan=?,process_after=NULL WHERE id=?',
        [result.status, result.note, extension.id]);
    });
  }
}
