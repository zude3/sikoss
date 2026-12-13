import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import { once } from 'node:events';
import { createApp } from '../src/app.js';
import { config } from '../src/config.js';
import { createPool, one, sql } from '../src/db/index.js';
import { addDays, addMonths, today } from '../src/modules/booking/calendar.js';
import { decideBooking } from '../src/modules/booking/routes.js';
import { ensureBills, refreshBilling } from '../src/modules/billing/routes.js';
import { refreshComplaints } from '../src/modules/complaints/routes.js';

const cfg = {
  ...config(), demo: true, lateFeePercentPerDay: 1, lateFeeMaxPercent: 10,
  extensionMaxDays: 14, extensionApproveDays: 7, paymentCodeTtlMinutes: 1440,
};
const pool = createPool();
const connection = await pool.getConnection().catch(async error => {
  await pool.end();
  throw error;
});
const runId = randomUUID();
const propertyName = 'SiKos smoke ' + runId;
const email = 'sikos-smoke-' + runId + '@example.test';
const otherEmail = 'sikos-other-' + runId + '@example.test';
const png = Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/TF0AAAAASUVORK5CYII=', 'base64');
const execute = connection.execute.bind(connection);
let savepoint = 0;
let server;

// All API mutations run in one outer transaction. Route-level commits release
// savepoints, so the test can roll back the complete scenario.
const db = {
  execute,
  getConnection: async () => {
    const checkpoint = 'sikos_smoke_' + (++savepoint);
    return {
      execute,
      query: statement => {
        assert.equal(statement, 'SET TRANSACTION ISOLATION LEVEL READ COMMITTED');
      },
      beginTransaction: () => connection.query('SAVEPOINT ' + checkpoint),
      commit: () => connection.query('RELEASE SAVEPOINT ' + checkpoint),
      rollback: async () => {
        await connection.query('ROLLBACK TO SAVEPOINT ' + checkpoint);
        await connection.query('RELEASE SAVEPOINT ' + checkpoint);
      },
      release() {},
    };
  },
};

function form(fields = {}, withPhoto = true) {
  const body = new FormData();
  for (const [key, value] of Object.entries(fields)) body.set(key, String(value));
  for (let index = 0; index < Number(withPhoto); index++) {
    body.append('photo', new Blob([png], { type: 'image/png' }), 'uji-' + index + '.png');
  }
  return body;
}

try {
  const transport = connection.connection.stream;
  assert.ok(transport.encrypted && transport.authorized,
    'Koneksi pengujian harus memakai TLS dengan sertifikat dan hostname yang valid.');
  await connection.query('SET TRANSACTION ISOLATION LEVEL READ COMMITTED');
  await connection.beginTransaction();
  server = createApp(db, cfg).listen(0, '127.0.0.1');
  await once(server, 'listening');
  const base = 'http://127.0.0.1:' + server.address().port;

  async function call(path, { method = 'GET', token, body, status = 200, requestKey } = {}) {
    const headers = token ? { Authorization: 'Bearer ' + token } : {};
    if (requestKey) headers['Idempotency-Key'] = requestKey;
    if (body && !(body instanceof FormData)) {
      headers['Content-Type'] = 'application/json';
      body = JSON.stringify(body);
    }
    const response = await fetch(base + path, { method, headers, body });
    if (!response.headers.get('content-type')?.includes('application/json') && response.status === 200) {
      assert.equal(status, 200);
      return Buffer.from(await response.arrayBuffer());
    }
    const result = response.status === 204 ? null : await response.json();
    assert.equal(response.status, status, method + ' ' + path + ' (' + (result?.error?.code ?? '') + ')');
    return result;
  }

  assert.equal((await call('/health')).database, 'terhubung');
  const registered = await call('/api/auth/register', { method: 'POST', status: 201, body: { name: 'Penyewa Uji', email, password: runId } });
  const signedIn = await call('/api/auth/login', { method: 'POST', body: { email, password: runId } });
  assert.equal(signedIn.user.id, registered.user.id);
  const other = await call('/api/auth/register', { method: 'POST', status: 201, body: { name: 'Penyewa Uji Kedua', email: otherEmail, password: runId } });
  const owner = { token: signedIn.token };
  const outsider = { token: other.token };
  const current = today(cfg.timeZone);

  const kos = await sql(db, 'INSERT INTO kos (nama,alamat,lat,lng,nama_pemilik,kontak_pemilik) VALUES (?,?,?,?,?,?)',
    [propertyName, 'Alamat uji', -7.77, 110.41, 'Pemilik Uji', '080000000000']);
  const room = await sql(db, 'INSERT INTO kamar (kos_id,nomor,harga) VALUES (?,?,?)', [kos.insertId, 'U01', 1000000]);
  const propertyPath = '/api/catalog/properties/' + kos.insertId;
  const searchPath = '/api/catalog/properties?q=' + encodeURIComponent(runId) + '&min=800000&max=1500000&sort=price&record=1';
  const found = await call(searchPath, owner);
  assert.equal(found[0].id, kos.insertId);
  assert.equal((await call('/kos/' + kos.insertId)).kamar[0].id, room.insertId);
  await call(searchPath, owner);
  const savedSearches = await call('/api/catalog/history', owner);
  assert.equal(savedSearches.length, 1);
  const [history] = savedSearches;
  assert.deepEqual(history.criteria, { min: 800000, max: 1500000, facilities: [], sort: 'price' });
  await call('/api/catalog/history/' + history.id, { ...owner, method: 'PATCH', status: 204,
    body: { keyword: 'uji', criteria: { min: 900000, max: 2000000, facilities: [], sort: 'name' } } });
  assert.equal((await call('/api/catalog/history', owner))[0].criteria.min, 900000);
  await call('/api/catalog/favorites/' + kos.insertId, { ...owner, method: 'PUT', status: 204, body: { alerts: false } });
  assert.equal((await call('/api/catalog/favorites', owner))[0].favorite_alerts, 0);
  console.log('M1: katalog lama dan baru, favorit, riwayat lulus.');

  const startsOn = addDays(current, 10);
  const formBooking = { type_id: room.insertId, starts_on: startsOn, months: 1 };
  function bookingPushes(bookingId) {
    return sql(db, `SELECT n.user_id,n.title,o.status FROM fcm_outbox o
      JOIN notifications n ON n.id=o.notification_id
      WHERE n.module='booking' AND n.entity_id=? ORDER BY o.id`, [bookingId]);
  }
  const requestKey = randomUUID();
  const booking = await call('/api/bookings', { ...owner, method: 'POST', status: 201, body: formBooking, requestKey });
  assert.deepEqual(await bookingPushes(booking.id), []);
  assert.equal((await call('/api/bookings', { ...owner, method: 'POST', body: formBooking, requestKey })).id, booking.id);
  await call('/api/bookings', { ...owner, method: 'POST', status: 409, body: { ...formBooking, months: 2 }, requestKey });
  const rescheduled = await call('/api/bookings/' + booking.id, { ...owner, method: 'PATCH',
    body: { starts_on: addDays(startsOn, 1), version: 0 } });
  assert.equal(rescheduled.version, 1);
  await call('/api/bookings/' + booking.id, { ...owner, method: 'PATCH', status: 409, body: { starts_on: startsOn, version: 0 } });
  const collision = await call('/api/bookings', { ...outsider, method: 'POST', status: 201, body: formBooking });
  await sql(db, 'UPDATE booking_modul2 SET decision_due_at_v2=UTC_TIMESTAMP(3) WHERE booking_id IN (?,?)', [booking.id, collision.id]);
  await decideBooking(db, booking, current, ensureBills);
  await decideBooking(db, collision, current, ensureBills);
  await decideBooking(db, booking, current, ensureBills);
  assert.deepEqual(await bookingPushes(booking.id), [
    { user_id: signedIn.user.id, title: 'Booking disetujui', status: 'pending' },
  ]);
  assert.deepEqual(await bookingPushes(collision.id), [
    { user_id: other.user.id, title: 'Booking ditolak', status: 'pending' },
  ]);
  const approved = await call('/api/bookings/' + booking.id, owner);
  assert.equal(approved.status, 'approved');
  assert.equal(approved.can_cancel, true);
  assert.equal((await call('/api/bookings/' + collision.id, outsider)).status, 'rejected');
  await call('/api/bookings/' + booking.id, { ...outsider, status: 404 });
  const availabilityPath = '/api/bookings/availability?room_id=' + room.insertId + '&months=1&starts_on=';
  const occupied = await call(availabilityPath + startsOn, owner);
  assert.equal(occupied.available, false);
  assert.equal(occupied.suggestions[0].starts_on, approved.ends_on);
  assert.equal((await call(availabilityPath + approved.ends_on, owner)).available, true);
  await call('/api/bookings/' + booking.id + '/extensions', { ...owner, method: 'POST', body: { months: 1 }, status: 409 });
  console.log('M2: persetujuan, bentrok, rekomendasi tanggal, dan kepemilikan lulus.');

  const invoices = await call('/api/bills', owner);
  const bill = invoices.find(row => row.booking_id === booking.id);
  assert.ok(bill);
  const billPath = '/api/bills/' + bill.id;
  const quotePath = billPath + '/quote?date=' + current;
  const extensionsPath = billPath + '/extensions';
  const codesPath = billPath + '/payment-codes';
  const oldDue = addDays(current, -3);
  await sql(db, 'UPDATE tagihan SET jatuh_tempo=? WHERE id=?', [oldDue, bill.id]);
  const quote = await call(quotePath, owner);
  assert.equal(quote.late_days, 3);
  assert.equal(quote.total_due, 1_030_000);
  await call(billPath + '/quote?date=' + addDays(current, -1), { ...owner, status: 400 });
  for (const path of [billPath, quotePath, extensionsPath, codesPath, billPath + '/proof']) {
    await call(path, { ...outsider, status: 404 });
  }

  function requestExtension(days) {
    return call(extensionsPath, {
      ...owner, method: 'POST', status: 201,
      body: { requested_due_on: addDays(oldDue, days), reason: 'Menunggu gaji bulanan' },
    });
  }
  function createCode(method) {
    return call(codesPath, { ...owner, method: 'POST', status: 201, body: { method } });
  }
  async function processExtension(request) {
    await sql(db, 'UPDATE perpanjangan_tagihan SET process_after=UTC_TIMESTAMP(3) WHERE id=?', [request.id]);
    await refreshBilling(db, cfg, current);
    return (await call(extensionsPath, owner)).find(row => row.id === request.id);
  }

  const firstCode = await createCode('transfer_bank');
  assert.match(firstCode.code, /^\d{12}$/);
  assert.equal(firstCode.method, 'bank_transfer');
  assert.equal(firstCode.amount, quote.total_due);
  assert.ok(firstCode.seconds_left > 0);
  await call(codesPath + '/' + firstCode.id, { ...outsider, method: 'DELETE', status: 404 });
  await call(codesPath, { ...outsider, method: 'POST', status: 404, body: { method: 'ewallet' } });
  cfg.billingSimulationUsers = [signedIn.user.id];
  const rejectedExtension = await requestExtension(8);
  assert.equal(rejectedExtension.status, 'pending');
  await call(extensionsPath + '/' + rejectedExtension.id, { ...outsider, method: 'DELETE', status: 404 });
  await call(extensionsPath, { ...owner, method: 'POST', status: 409,
    body: { requested_due_on: addDays(oldDue, 7), reason: rejectedExtension.reason } });
  assert.equal((await processExtension(rejectedExtension)).status, 'rejected');
  assert.equal((await call(billPath, owner)).due_on, oldDue);

  const cancelledExtension = await requestExtension(5);
  await call(extensionsPath + '/' + cancelledExtension.id, { ...owner, method: 'DELETE', status: 204 });
  assert.equal((await call(extensionsPath, owner))[0].status, 'cancelled');
  const approvedExtension = await requestExtension(7);
  assert.equal((await processExtension(approvedExtension)).status, 'approved');
  const adjustedBill = await call(billPath, owner);
  assert.equal(adjustedBill.due_on, addDays(oldDue, 7));
  assert.equal(adjustedBill.can_extend, false);
  assert.equal(adjustedBill.late_fee, 0);
  assert.equal((await call(quotePath, owner)).total_due, 1_000_000);
  assert.equal((await call(codesPath, owner))[0].amount_changed, true);

  const replacement = await createCode('ewallet');
  assert.notEqual(replacement.code, firstCode.code);
  assert.equal(replacement.amount, 1_000_000);
  assert.deepEqual((await call(codesPath, owner)).map(row => row.status), ['active', 'cancelled']);
  await call(codesPath + '/' + replacement.id, { ...owner, method: 'DELETE', status: 204 });
  await call(codesPath + '/' + replacement.id, { ...owner, method: 'DELETE', status: 409 });
  assert.equal((await call(codesPath, owner))[0].status, 'cancelled');
  const expiring = await createCode('ewallet');
  await sql(db, "UPDATE kode_pembayaran SET kedaluwarsa_at=UTC_TIMESTAMP(3) WHERE id=?", [expiring.id]);
  const [expired] = await call(codesPath, owner);
  assert.equal(expired.status, 'expired');
  assert.equal(expired.seconds_left, 0);
  await refreshBilling(db, cfg, current);
  assert.equal((await one(db, 'SELECT status FROM kode_pembayaran WHERE id=?', [expiring.id])).status, 'kedaluwarsa');
  const toUse = await createCode('transfer_bank');
  for (const status of ['rejected', 'accepted']) {
    await call(billPath + '/proof', { ...owner, method: 'PUT', body: form(), status: 204 });
    assert.deepEqual(await call(billPath + '/proof', owner), png);
    const [used] = await call(codesPath, owner);
    assert.equal(used.id, toUse.id);
    assert.equal(used.status, 'used');
    assert.equal((await call(billPath, owner)).used_payment_code, toUse.code);
    const frozen = await call(billPath + '/quote?date=' + addDays(current, 12), owner);
    assert.equal(frozen.frozen, true);
    assert.equal(frozen.total_due, toUse.amount);
    await sql(db, 'UPDATE bukti_pembayaran SET process_after=UTC_TIMESTAMP(3) WHERE tagihan_id=?', [bill.id]);
    cfg.billingSimulationUsers = [other.user.id];
    await refreshBilling(db, cfg, current);
    assert.equal((await call(billPath, owner)).proof_status, 'pending');
    cfg.billingSimulationUsers = [signedIn.user.id];
    await refreshBilling(db, cfg, current);
    assert.equal((await call(billPath, owner)).proof_status, status);
  }
  await call(quotePath, { ...owner, status: 409 });
  await call(billPath + '/proof', { ...owner, method: 'DELETE', status: 409 });
  await call('/api/bookings/' + booking.id + '?version=' + approved.version, { ...owner, method: 'DELETE', status: 204 });
  const cancelled = await call('/api/bookings/' + booking.id, owner);
  assert.equal(cancelled.status, 'cancelled');
  assert.equal((await bookingPushes(booking.id)).length, 1);
  assert.equal(cancelled.version, 3);
  assert.equal(cancelled.timeline.length, 4);
  assert.equal((await call(billPath, owner)).status, 'paid');
  console.log('M3: tagihan, simulasi, perpanjangan, kode, bukti, dan lunas lulus.');

  async function lease(start) {
    return (await sql(db, "INSERT INTO booking (user_id,kamar_id,tgl_mulai,tgl_selesai,durasi_bulan,status) VALUES (?,?,?,?,1,'disetujui')",
      [signedIn.user.id, room.insertId, start, addMonths(start, 1)])).insertId;
  }
  const active = await lease(addDays(current, -5));
  const activeBooking = await call('/api/bookings/' + active, owner);
  assert.equal(activeBooking.can_extend, true);
  const extensionPath = '/api/bookings/' + active + '/extensions';
  const extensionRequest = { method: 'POST', body: { months: 1 } };
  await call(extensionPath, { ...outsider, ...extensionRequest, status: 404 });
  const blocking = await sql(db, `INSERT INTO booking (user_id,kamar_id,tgl_mulai,tgl_selesai,durasi_bulan,status)
    VALUES (?,?,?,?,1,'disetujui')`, [other.user.id, room.insertId, activeBooking.ends_on, addMonths(activeBooking.ends_on, 1)]);
  await call(extensionPath, { ...owner, ...extensionRequest, status: 409 });
  await sql(db, "UPDATE booking SET status='dibatalkan' WHERE id=?", [blocking.insertId]);
  const extensionKey = randomUUID();
  const extension = await call(extensionPath, { ...owner, ...extensionRequest, requestKey: extensionKey, status: 201 });
  assert.deepEqual(await bookingPushes(extension.id), []);
  assert.equal(extension.starts_on, activeBooking.ends_on);
  assert.equal(extension.extension_of, active);
  assert.equal((await call(extensionPath, { ...owner, ...extensionRequest, requestKey: extensionKey })).id, extension.id);
  await call(extensionPath, { ...owner, ...extensionRequest, status: 409 });
  await call('/api/bookings/' + extension.id, { ...owner, method: 'PATCH', body: { starts_on: addDays(extension.starts_on, 1) }, status: 409 });
  assert.equal((await call('/api/bookings/' + active, owner)).next_extension_id, extension.id);
  assert.equal((await call('/api/bills', owner)).some(row => row.booking_id === extension.id), false);
  await sql(db, 'UPDATE booking_modul2 SET decision_due_at_v2=UTC_TIMESTAMP(3) WHERE booking_id=?', [extension.id]);
  await decideBooking(db, extension, current, ensureBills);
  assert.equal((await call('/api/bookings/' + extension.id, owner)).status, 'approved');
  assert.deepEqual(await bookingPushes(extension.id), [
    { user_id: signedIn.user.id, title: 'Perpanjangan sewa disetujui', status: 'pending' },
  ]);
  const extensionBill = (await call('/api/bills', owner)).find(row => row.booking_id === extension.id);
  assert.equal(extensionBill.starts_on, activeBooking.ends_on);
  assert.equal(extensionBill.amount, activeBooking.monthly_price);
  console.log('M2: perpanjangan, cek bentrok, dan tagihan setelah persetujuan lulus.');
  const complaintFields = { booking_id: active, category: 'Air & pipa', description: 'Keran kamar bocor.' };
  await call('/api/complaints', { ...owner, method: 'POST', status: 413, body: form(complaintFields, 4) });
  const complaint = await call('/api/complaints', { ...owner, method: 'POST', status: 201, body: form(complaintFields, false) });
  const complaintPath = '/api/complaints/' + complaint.id;
  assert.deepEqual((await call(complaintPath, owner)).photos, []);
  await call(complaintPath, { ...owner, method: 'PATCH', status: 204, body: form({ ...complaintFields, keep_photo_ids: '' }, 3) });
  const { photos } = await call(complaintPath, owner);
  assert.equal(photos.length, 3);
  assert.deepEqual(await call(complaintPath + '/photos/' + photos[2].id, owner), png);
  await call(complaintPath + '/photos/' + photos[2].id, { ...outsider, status: 404 });
  assert.deepEqual(await call(complaintPath + '/photo', owner), png);
  for (const status of ['processing', 'ready']) {
    await sql(db, 'UPDATE komplain SET process_after=UTC_TIMESTAMP(3) WHERE id=?', [complaint.id]);
    await refreshComplaints(db, cfg);
    assert.equal((await call(complaintPath, owner)).status, status);
  }
  await call(complaintPath + '/confirm', { ...owner, method: 'POST', status: 204 });
  await call(complaintPath + '/rating', { ...owner, method: 'POST', status: 204, body: { stars: 4, comment: 'Sudah diperbaiki.' } });
  assert.equal((await call(complaintPath, owner)).handling_rating, 4);
  await call(complaintPath + '/rating', { ...owner, method: 'POST', status: 409, body: { stars: 3 } });
  await call(complaintPath + '/reopen', { ...owner, method: 'POST', status: 404 });
  assert.equal((await call(complaintPath, owner)).status, 'done');
  console.log('M4: foto opsional, progres, konfirmasi, dan penilaian sekali lulus.');

  const ended = await lease(addMonths(addDays(current, -7), -2));
  await call('/api/reviews', { ...owner, method: 'POST', status: 422,
    body: form({ booking_id: ended, stars: 4, comment: 'Singkat' }, false) });
  await call('/api/reviews', { ...owner, method: 'POST', status: 409,
    body: form({ booking_id: active, stars: 4, comment: 'Sewa aktif.' }, false) });
  const review = await call('/api/reviews', { ...owner, method: 'POST', status: 201,
    body: form({ booking_id: ended, stars: 4, comment: 'Pengalaman baik.' }) });
  assert.equal((await call(propertyPath, owner)).rating, 4);
  const secondEnded = await lease(addMonths(addDays(current, -7), -3));
  const lowerReview = await call('/api/reviews', { ...owner, method: 'POST', status: 201,
    body: form({ booking_id: secondEnded, stars: 2, comment: 'Perlu perbaikan fasilitas.' }, false) });
  assert.equal((await call('/api/reviews/property/' + kos.insertId + '?sort=lowest', owner)).reviews[0].id, lowerReview.id);
  await call('/api/reviews/' + lowerReview.id, { ...owner, method: 'DELETE', status: 204 });
  await call('/api/reviews/' + review.id, { ...owner, method: 'PATCH', status: 204,
    body: form({ stars: 5, comment: 'Pengalaman sangat baik.' }, false) });
  assert.equal((await call('/kos/' + kos.insertId)).rata_rata_rating, 5);
  assert.deepEqual(await call('/api/reviews/' + review.id + '/photo', owner), png);
  await call('/api/reviews/' + review.id, { ...owner, method: 'DELETE', status: 204 });
  assert.equal((await call(propertyPath, owner)).rating, null);
  const notifications = await call('/api/notifications', owner);
  assert.ok(notifications.some(row => row.module === 'booking'));
  await call('/api/notifications/' + notifications[0].id, { ...outsider, status: 404 });
  await call('/api/notifications/read', { ...owner, method: 'PATCH', status: 204 });
  assert.ok((await call('/api/notifications', owner)).every(row => row.read_at !== null));
  console.log('M5: ulasan pascasewa, foto, edit, hapus, dan agregasi rating lulus.');
} finally {
  try {
    if (server) await new Promise(resolve => server.close(resolve));
    await connection.rollback();
    assert.equal(await one(connection, 'SELECT id FROM users WHERE email=?', [email]), null);
    assert.equal(await one(connection, 'SELECT id FROM kos WHERE nama=?', [propertyName]), null);
    console.log('Transaksi uji dibatalkan. Data uji tidak tersimpan di database.');
  } finally {
    connection.release();
    await pool.end();
  }
}
