import { createHash } from 'node:crypto';
import { Router } from 'express';
import { choice, conflict, id, invalid, missing, number } from '../../errors.js';
import { one, secondsFromNowSql, sql, transaction } from '../../db/index.js';
import { addDays, addMonths, availableStartDates, leaseDates, today } from './calendar.js';
import { notify } from '../notifications/routes.js';

const databaseStatus = { pending: 'menunggu', approved: 'disetujui', rejected: 'ditolak', cancelled: 'dibatalkan' };
const labels = { pending: 'Menunggu', approved: 'Disetujui', rejected: 'Ditolak', cancelled: 'Dibatalkan' };
const extensionParent = "JSON_UNQUOTE(JSON_EXTRACT(m.history,'$[0].extension_of'))";
const decisionDeadline = 'COALESCE(m.decision_due_at_v2,m.decision_due_at)';
const fields = `SELECT b.id,b.user_id,b.kamar_id AS type_id,b.tgl_mulai AS starts_on,
  COALESCE(b.checkout_on,b.tgl_selesai) AS ends_on,b.checkout_on,
  b.durasi_bulan AS months,COALESCE(m.monthly_price,r.harga) AS monthly_price,b.created_at,b.alasan_penolakan,
  CASE b.status WHEN 'menunggu' THEN 'pending' WHEN 'ditolak' THEN 'rejected'
    WHEN 'dibatalkan' THEN 'cancelled' ELSE 'approved' END AS status,
  m.history,COALESCE(m.version,0) AS version,b.status AS stored_status,${extensionParent} AS extension_of,
  r.nomor AS room_type,r.kos_id AS property_id,p.nama AS property_name,p.lat,p.lng,p.alamat AS address,
  IF(b.status IN ('disetujui','selesai'),r.nomor,NULL) AS room_label,
  IF(b.status IN ('disetujui','selesai'),r.id,NULL) AS room_id
  FROM booking b JOIN kamar r ON r.id=b.kamar_id JOIN kos p ON p.id=r.kos_id
  LEFT JOIN booking_modul2 m ON m.booking_id=b.id `;

function response(booking, currentDate) {
  const { history, stored_status: storedStatus, extension_of: extensionOf, ...data } = booking;
  if (extensionOf != null) data.extension_of = Number(extensionOf);
  if (!currentDate) return data;
  const entries = typeof history === 'string' ? JSON.parse(history) : history;
  const kinds = {
    created: 'pending', submitted: 'pending', requested: 'pending', rescheduled: 'pending', edited: 'pending',
    date_changed: 'pending', datesChanged: 'pending', menunggu: 'pending', disetujui: 'approved', selesai: 'done',
    ditolak: 'rejected', dibatalkan: 'cancelled', canceled: 'cancelled',
  };
  const timeline = Array.isArray(entries) ? entries.map(entry => ({
    status: kinds[entry.kind] ?? (labels[entry.kind] ? entry.kind : booking.status),
    note: entry.note ?? '',
    created_at: typeof entry.at === 'string' ? entry.at.replace('T', ' ').replace(/Z$/, '') : booking.created_at,
  })).reverse() : [];
  if (!timeline.length) timeline.push({
    status: booking.status, note: booking.alasan_penolakan ?? '', created_at: booking.created_at,
  });
  return { ...data, timeline,
    can_finish: activeLease(storedStatus, booking.starts_on, booking.ends_on, currentDate),
    can_cancel: ['menunggu', 'disetujui'].includes(storedStatus) && booking.starts_on > currentDate };
}

async function event(db, booking, status, note, shouldNotify = true, versionIncrement = 1, details = {}) {
  const timestamp = new Date().toISOString();
  const entry = JSON.stringify({ at: timestamp, kind: status, note, ...details });
  await sql(db, "UPDATE booking_modul2 SET history=JSON_ARRAY_APPEND(history,'$',CAST(? AS JSON)),version=version+? WHERE booking_id=?",
    [entry, versionIncrement, booking.id]);
  if (!shouldNotify) return;
  const decided = status === 'approved' || status === 'rejected';
  const subject = decided && booking.extension_of != null ? 'Perpanjangan sewa' : 'Booking';
  await notify(db, booking.user_id, 'booking', booking.id, subject + ' ' + labels[status].toLowerCase(), note,
    decided ? 'booking:' + booking.id + ':' + status : null, { push: decided });
}

async function owned(db, bookingId, userId, lock = false) {
  const row = await one(db, lock
    ? 'SELECT id,user_id,kamar_id,durasi_bulan,status,tgl_mulai,tgl_selesai FROM booking WHERE id=? AND user_id=? FOR UPDATE'
    : fields + 'WHERE b.id=? AND b.user_id=?', [bookingId, userId]);
  if (!row) throw missing('Booking tidak ditemukan.');
  if (!lock) return row;
  const metadata = await one(db, `SELECT COALESCE(m.version,0) AS version,
    COALESCE(m.monthly_price,r.harga) AS monthly_price,${extensionParent} AS extension_of FROM kamar r
    LEFT JOIN booking_modul2 m ON m.booking_id=? WHERE r.id=?`, [bookingId, row.kamar_id]);
  return { ...row, ...metadata };
}

function checkVersion(booking, submitted) {
  if (submitted !== undefined && number(submitted, 'Versi booking', 0, 4294967295) !== booking.version) {
    throw conflict('Booking sudah berubah. Muat ulang sebelum melanjutkan.');
  }
}

function occupiedRoomPeriods(db, roomId, startsOn, endsOn) {
  return sql(db, `SELECT tgl_mulai AS starts_on,COALESCE(checkout_on,tgl_selesai) AS ends_on FROM booking
    WHERE kamar_id=? AND status IN ('disetujui','selesai')
    AND tgl_mulai<? AND COALESCE(checkout_on,tgl_selesai)>?
    AND tgl_mulai<COALESCE(checkout_on,tgl_selesai) ORDER BY tgl_mulai, tgl_selesai`,
  [roomId, endsOn, startsOn]);
}

function roomForBooking(db, roomId) {
  return one(db, `SELECT r.harga FROM kamar r JOIN kos p ON p.id=r.kos_id
    WHERE r.id=? AND r.tersedia=1 AND p.aktif=1`, [roomId]);
}

function bookingRequest(req, payload) {
  const key = req.get('Idempotency-Key') ?? null;
  if (key !== null && !/^[A-Za-z0-9_-]{1,64}$/.test(key)) throw invalid('Kunci pengajuan tidak valid.');
  const hash = key === null ? null : createHash('sha256').update(JSON.stringify(payload)).digest('hex');
  return { key, hash };
}

async function previousBooking(conn, userId, { key, hash }) {
  if (key === null) return null;
  await one(conn, 'SELECT id FROM users WHERE id=? FOR UPDATE', [userId]);
  const previous = await one(conn, 'SELECT booking_id,request_hash FROM booking_modul2 WHERE user_id=? AND request_key=?',
    [userId, key]);
  if (previous && hash !== previous.request_hash) throw conflict('Kunci pengajuan sudah digunakan untuk data booking lain.');
  return previous?.booking_id ?? null;
}

async function createPendingBooking(conn, cfg, userId, roomId, dates, price, request, extensionOf = null) {
  const inserted = await sql(conn, `INSERT INTO booking (user_id,kamar_id,tgl_mulai,tgl_selesai,durasi_bulan,status)
    VALUES (?,?,?,?,?,'menunggu')`, [userId, roomId, dates.startsOn, dates.endsOn, dates.months]);
  // Older workers read only decision_due_at, which stays NULL for new requests.
  await sql(conn, `INSERT INTO booking_modul2 (booking_id,user_id,monthly_price,decision_due_at_v2,history,request_key,request_hash)
    VALUES (?,?,?,${secondsFromNowSql},JSON_ARRAY(),?,?)`,
    [inserted.insertId, userId, price, cfg.bookingDelay, request.key, request.hash]);
  const note = extensionOf === null
    ? 'Pengajuan diterima. Ketersediaan kamar akan diperiksa.'
    : 'Pengajuan perpanjangan diterima. Ketersediaan periode berikutnya akan diperiksa.';
  await event(conn, { id: inserted.insertId, user_id: userId }, 'pending', note, true, 0,
    extensionOf === null ? {} : { extension_of: extensionOf });
  return inserted.insertId;
}

function activeLease(status, startsOn, endsOn, current) {
  return status === 'disetujui' && startsOn <= current && endsOn > current;
}

function currentExtension(db, userId, bookingId) {
  return one(db, `SELECT b.id FROM booking b JOIN booking_modul2 m ON m.booking_id=b.id
    WHERE b.user_id=? AND b.status IN ('menunggu','disetujui')
    AND ${extensionParent}=? ORDER BY b.id DESC LIMIT 1`, [userId, String(bookingId)]);
}

export function bookingRoutes(db, cfg) {
  const router = Router();
  router.get('/availability', async (req, res) => {
    const roomId = id(req.query.room_id);
    const months = number(req.query.months, 'Durasi sewa', 1, 12);
    const current = today(cfg.timeZone);
    const { startsOn, endsOn } = leaseDates(req.query.starts_on, months, current);
    const room = await one(db, `SELECT r.tersedia FROM kamar r JOIN kos p ON p.id=r.kos_id
      WHERE r.id=? AND p.aktif=1`, [roomId]);
    if (!room) throw missing('Kamar tidak ditemukan.');
    const lastDate = addMonths(current, 12);
    const reservations = room.tersedia
      ? await occupiedRoomPeriods(db, roomId, startsOn, addMonths(lastDate, months))
      : [];
    const available = Boolean(room.tersedia) &&
      !reservations.some(row => row.starts_on < endsOn && row.ends_on > startsOn);
    const suggestions = !available && room.tersedia
      ? availableStartDates(addDays(startsOn, 1), lastDate, months, reservations)
      : [];
    res.json({ room_id: roomId, starts_on: startsOn, ends_on: endsOn, available, suggestions });
  });
  router.get('/', async (req, res) => {
    const where = ['b.user_id=?'];
    const values = [req.user.id];
    if (req.query.status !== undefined) {
      const status = choice(req.query.status, Object.keys(labels), 'Status booking');
      if (status === 'approved') {
        where.push("b.status IN ('disetujui','selesai')");
      } else {
        where.push('b.status=?');
        values.push(databaseStatus[status]);
      }
    }
    if (req.query.lease !== undefined) {
      const lease = choice(req.query.lease, ['active', 'ended'], 'Masa sewa');
      const current = today(cfg.timeZone);
      if (lease === 'active') {
        where.push("b.status='disetujui' AND b.tgl_mulai<=? AND b.tgl_selesai>?");
        values.push(current, current);
      } else {
        where.push("b.status IN ('disetujui','selesai') AND COALESCE(b.checkout_on,b.tgl_selesai)<=? AND NOT EXISTS (SELECT 1 FROM ulasan v WHERE v.booking_id=b.id)");
        values.push(current);
      }
    }
    const rows = await sql(db, fields + 'WHERE ' + where.join(' AND ') + ' ORDER BY b.id DESC LIMIT 150', values);
    res.json(rows.map(row => ({
      ...response(row),
      ...(req.query.lease === 'active' ? { can_finish: true } : {}),
    })));
  });
  router.post('/', async (req, res) => {
    const roomId = id(req.body?.room_id ?? req.body?.type_id);
    const request = bookingRequest(req, [roomId, req.body?.starts_on, req.body?.months]);
    const result = await transaction(db, async conn => {
      const previous = await previousBooking(conn, req.user.id, request);
      if (previous !== null) return { id: previous, created: false };
      const dates = leaseDates(req.body?.starts_on, req.body?.months, today(cfg.timeZone));
      const room = await roomForBooking(conn, roomId);
      if (!room) throw missing('Kamar tidak tersedia.');
      const bookingId = await createPendingBooking(conn, cfg, req.user.id, roomId, dates, room.harga, request);
      return { id: bookingId, created: true };
    });
    res.status(result.created ? 201 : 200).json(response(await owned(db, result.id, req.user.id)));
  });
  router.get('/:id', async (req, res) => {
    const booking = await owned(db, id(req.params.id), req.user.id);
    const current = today(cfg.timeZone);
    const active = activeLease(booking.stored_status, booking.starts_on, booking.ends_on, current);
    const next = active ? await currentExtension(db, req.user.id, booking.id) : null;
    const complaints = await sql(db, `SELECT c.id,c.deskripsi AS description,
      COALESCE(c.kategori_detail,CASE c.kategori WHEN 'air' THEN 'Air & pipa' WHEN 'listrik' THEN 'Listrik & pencahayaan'
      WHEN 'furnitur' THEN 'Perabot' WHEN 'kebersihan' THEN 'Kebersihan' ELSE 'Lainnya' END) AS category,
      CASE c.status WHEN 'diterima' THEN 'received' WHEN 'diproses' THEN 'processing'
      ELSE IF(c.dikonfirmasi=1,'done','ready') END AS status
      FROM komplain c WHERE c.booking_id=? AND c.user_id=? ORDER BY c.id DESC`, [booking.id, req.user.id]);
    for (const complaint of complaints) {
      complaint.photos = await sql(db, 'SELECT id FROM komplain_foto WHERE komplain_id=? AND photo IS NOT NULL ORDER BY urutan,id', [complaint.id]);
    }
    res.json({ ...response(booking, current), can_extend: active && next === null, next_extension_id: next?.id ?? null, complaints });
  });
  router.post('/:id/finish', async (req, res) => {
    const bookingId = id(req.params.id);
    await transaction(db, async conn => {
      const booking = await owned(conn, bookingId, req.user.id, true);
      if (booking.status === 'selesai') return;
      checkVersion(booking, req.body?.version);
      const current = today(cfg.timeZone);
      if (!activeLease(booking.status, booking.tgl_mulai, booking.tgl_selesai, current)) {
        throw conflict('Hanya masa sewa aktif yang bisa diselesaikan.');
      }
      await sql(conn, "UPDATE booking SET status='selesai',checkout_on=? WHERE id=?", [current, bookingId]);
      await sql(conn, 'INSERT INTO booking_modul2 (booking_id,user_id,monthly_price,history) VALUES (?,?,?,JSON_ARRAY()) ON DUPLICATE KEY UPDATE decision_due_at=NULL,decision_due_at_v2=NULL',
        [bookingId, req.user.id, booking.monthly_price]);
      await event(conn, booking, 'selesai', 'Penyewa menyelesaikan masa sewa lebih awal.', false);
    });
    res.sendStatus(204);
  });
  router.post('/:id/extensions', async (req, res) => {
    const bookingId = id(req.params.id);
    const months = number(req.body?.months, 'Durasi perpanjangan', 1, 12);
    const request = bookingRequest(req, ['extension', bookingId, months]);
    const result = await transaction(db, async conn => {
      const previous = await previousBooking(conn, req.user.id, request);
      if (previous !== null) return { id: previous, created: false };
      const booking = await owned(conn, bookingId, req.user.id, true);
      const current = today(cfg.timeZone);
      if (!activeLease(booking.status, booking.tgl_mulai, booking.tgl_selesai, current)) {
        throw conflict('Perpanjangan hanya tersedia selama masa sewa aktif.');
      }
      if (await currentExtension(conn, req.user.id, booking.id)) {
        throw conflict('Booking ini sudah memiliki pengajuan perpanjangan.');
      }
      const dates = leaseDates(booking.tgl_selesai, months, current);
      const room = await roomForBooking(conn, booking.kamar_id);
      const overlaps = await occupiedRoomPeriods(conn, booking.kamar_id, dates.startsOn, dates.endsOn);
      if (!room || overlaps.length) throw conflict('Kamar tidak tersedia untuk periode perpanjangan.');
      const extensionId = await createPendingBooking(conn, cfg, req.user.id, booking.kamar_id, dates, booking.monthly_price, request, booking.id);
      return { id: extensionId, created: true };
    });
    res.status(result.created ? 201 : 200).json(response(await owned(db, result.id, req.user.id)));
  });
  router.patch('/:id', async (req, res) => {
    const bookingId = id(req.params.id);
    await transaction(db, async conn => {
      const booking = await owned(conn, bookingId, req.user.id, true);
      checkVersion(booking, req.body?.version);
      if (booking.status !== 'menunggu') throw conflict('Tanggal hanya dapat diubah saat booking menunggu.');
      if (booking.extension_of != null) throw conflict('Tanggal perpanjangan mengikuti akhir masa sewa sebelumnya.');
      const dates = leaseDates(req.body?.starts_on, booking.durasi_bulan, today(cfg.timeZone));
      await sql(conn, 'UPDATE booking SET tgl_mulai=?,tgl_selesai=? WHERE id=?', [dates.startsOn, dates.endsOn, bookingId]);
      await sql(conn, `UPDATE booking_modul2 SET decision_due_at=NULL,decision_due_at_v2=${secondsFromNowSql} WHERE booking_id=?`, [cfg.bookingDelay, bookingId]);
      await event(conn, booking, 'pending', 'Tanggal masuk diperbarui.', false);
    });
    res.json(response(await owned(db, bookingId, req.user.id)));
  });
  router.delete('/:id', async (req, res) => {
    const bookingId = id(req.params.id);
    await transaction(db, async conn => {
      const booking = await owned(conn, bookingId, req.user.id, true);
      if (booking.status === 'dibatalkan') return;
      checkVersion(booking, req.query.version);
      if (!['menunggu', 'disetujui'].includes(booking.status) || booking.tgl_mulai <= today(cfg.timeZone)) {
        throw conflict('Booking menunggu atau disetujui hanya bisa dibatalkan sebelum tanggal mulai.');
      }
      await sql(conn, "UPDATE booking SET status='dibatalkan' WHERE id=?", [bookingId]);
      await sql(conn, 'INSERT INTO booking_modul2 (booking_id,user_id,monthly_price,history) VALUES (?,?,?,JSON_ARRAY()) ON DUPLICATE KEY UPDATE decision_due_at=NULL,decision_due_at_v2=NULL',
        [bookingId, req.user.id, booking.monthly_price]);
      await event(conn, booking, 'cancelled', 'Booking dibatalkan oleh penyewa.');
    });
    res.sendStatus(204);
  });
  return router;
}

export function dueBookings(db) {
  return sql(db, `SELECT b.id,b.kamar_id AS type_id FROM booking_modul2 m JOIN booking b ON b.id=m.booking_id
    WHERE b.status='menunggu' AND ${decisionDeadline}<=UTC_TIMESTAMP(3) ORDER BY ${decisionDeadline},b.id LIMIT 50`);
}

export async function decideBooking(db, candidate, currentDate, onApproval) {
  return transaction(db, async conn => {
    const room = await one(conn, 'SELECT id,tersedia FROM kamar WHERE id=? FOR UPDATE', [candidate.type_id]);
    const booking = await one(conn, `SELECT b.id,b.user_id,b.kamar_id,b.tgl_mulai AS starts_on,b.tgl_selesai AS ends_on,
      b.durasi_bulan AS months,m.monthly_price,${extensionParent} AS extension_of
      FROM booking b JOIN booking_modul2 m ON m.booking_id=b.id
      WHERE b.id=? AND b.status='menunggu' AND ${decisionDeadline}<=UTC_TIMESTAMP(3) FOR UPDATE`, [candidate.id]);
    if (!booking || booking.kamar_id !== candidate.type_id) return;
    const overlapping = await occupiedRoomPeriods(conn, booking.kamar_id, booking.starts_on, booking.ends_on);
    const approved = Boolean(room?.tersedia && !overlapping.length && booking.starts_on >= currentDate);
    const status = approved ? 'approved' : 'rejected';
    const note = approved ? 'Kamar tersedia. Pengajuan Anda disetujui.' : 'Jadwal bentrok, kamar tidak tersedia, atau tanggal mulai telah lewat.';
    await sql(conn, 'UPDATE booking SET status=?,alasan_penolakan=? WHERE id=?', [databaseStatus[status], approved ? null : note, booking.id]);
    await sql(conn, 'UPDATE booking_modul2 SET decision_due_at=NULL,decision_due_at_v2=NULL WHERE booking_id=?', [booking.id]);
    await event(conn, booking, status, note);
    if (approved) await onApproval(conn, booking, currentDate);
  });
}
