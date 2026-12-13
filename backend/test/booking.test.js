import assert from 'node:assert/strict';
import { once } from 'node:events';
import { readFileSync } from 'node:fs';
import { DatabaseSync } from 'node:sqlite';
import test from 'node:test';
import express from 'express';
import { addDays, addMonths, today } from '../src/modules/booking/calendar.js';
import { secondsFromNowSql } from '../src/db/index.js';
import { bookingRoutes, decideBooking, dueBookings } from '../src/modules/booking/routes.js';

const decisionMigration = readFileSync(new URL('../migrations/022_booking_decision_v2.sql', import.meta.url), 'utf8');

async function bookingFixture(t) {
  const database = new DatabaseSync(':memory:');
  const timeZone = 'Asia/Jakarta';
  const current = today(timeZone);
  database.function('JSON_UNQUOTE', value => value == null ? null : String(value));
  database.function('IF', (condition, whenTrue, whenFalse) => condition ? whenTrue : whenFalse);
  database.exec(`
    CREATE TABLE users (id INTEGER PRIMARY KEY);
    CREATE TABLE kos (
      id INTEGER PRIMARY KEY, aktif INTEGER NOT NULL, nama TEXT DEFAULT 'Kos Uji',
      lat REAL, lng REAL, alamat TEXT
    );
    CREATE TABLE kamar (
      id INTEGER PRIMARY KEY, kos_id INTEGER, harga INTEGER, tersedia INTEGER,
      nomor TEXT DEFAULT 'A-01'
    );
    CREATE TABLE booking (
      id INTEGER PRIMARY KEY, user_id INTEGER, kamar_id INTEGER, durasi_bulan INTEGER,
      status TEXT, tgl_mulai TEXT, tgl_selesai TEXT, checkout_on TEXT, alasan_penolakan TEXT,
      created_at TEXT DEFAULT CURRENT_TIMESTAMP
    );
    CREATE TABLE booking_modul2 (
      booking_id INTEGER PRIMARY KEY, user_id INTEGER, version INTEGER DEFAULT 0,
      monthly_price INTEGER, history TEXT, decision_due_at TEXT,
      request_key TEXT, request_hash TEXT, UNIQUE(user_id,request_key)
    );
    CREATE TABLE notifications (
      id INTEGER PRIMARY KEY, user_id INTEGER, module TEXT, entity_id INTEGER,
      title TEXT, message TEXT, event_key TEXT, created_at TEXT,
      UNIQUE(user_id,event_key)
    );
    CREATE TABLE fcm_outbox (
      id INTEGER PRIMARY KEY, notification_id INTEGER UNIQUE, status TEXT,
      attempts INTEGER, next_attempt_at TEXT, created_at TEXT
    );
    CREATE TABLE ulasan (booking_id INTEGER PRIMARY KEY);
    INSERT INTO users VALUES (1),(2);
    INSERT INTO kos (id,aktif) VALUES (1,1),(2,0);
    INSERT INTO kamar (id,kos_id,harga,tersedia) VALUES
      (11,1,900000,1),(12,1,900000,0),(13,2,900000,1);
  `);
  const insertBooking = database.prepare(`INSERT INTO booking
    (id,user_id,kamar_id,durasi_bulan,status,tgl_mulai,tgl_selesai)
    VALUES (?, ?, 11, 1, ?, ?, ?)`);
  const checkout = addDays(current, 5);
  insertBooking.run(41, 1, 'disetujui', current, checkout);
  insertBooking.run(42, 2, 'menunggu', checkout, addMonths(checkout, 1));
  insertBooking.run(43, 1, 'disetujui', addDays(current, 8), addMonths(current, 1));
  insertBooking.run(44, 1, 'disetujui', addMonths(current, -1), current);
  database.exec(`INSERT INTO booking_modul2 (booking_id,user_id,version,monthly_price,history)
    VALUES (41,1,2,900000,'[]'),(42,2,0,900000,'[]'),(43,1,2,900000,'[]'),(44,1,1,900000,'[]')`);
  database.exec(decisionMigration);

  const connection = {
    async query() {},
    async beginTransaction() { database.exec('BEGIN'); },
    async commit() { database.exec('COMMIT'); },
    async rollback() { database.exec('ROLLBACK'); },
    release() {},
    async execute(statement, parameters = []) {
      const query = database.prepare(statement
        .replace(/\s+FOR UPDATE\b/g, '')
        .replaceAll(secondsFromNowSql, "datetime('now', '+' || ? || ' seconds')")
        .replaceAll("JSON_ARRAY_APPEND(history,'$',CAST(? AS JSON))", "JSON_INSERT(history,'$[#]',JSON(?))")
        .replaceAll('ON DUPLICATE KEY UPDATE id=id', 'ON CONFLICT DO NOTHING')
        .replaceAll('ON DUPLICATE KEY UPDATE notification_id=notification_id', 'ON CONFLICT(notification_id) DO NOTHING')
        .replaceAll('ON DUPLICATE KEY UPDATE decision_due_at=NULL', 'ON CONFLICT(booking_id) DO UPDATE SET decision_due_at=NULL')
        .replaceAll('UTC_TIMESTAMP(3)', 'CURRENT_TIMESTAMP'));
      if (/^\s*SELECT\b/i.test(statement)) return [query.all(...parameters)];
      const result = query.run(...parameters);
      return [{ affectedRows: Number(result.changes), insertId: Number(result.lastInsertRowid) }];
    },
  };
  const pool = {
    execute: connection.execute,
    async getConnection() { return connection; },
  };
  const app = express();
  app.use(express.json());
  app.use((req, _res, next) => {
    req.user = { id: Number(req.get('X-Test-User') ?? 1) };
    next();
  });
  app.use('/bookings', bookingRoutes(pool, { timeZone, bookingDelay: 10 }));
  app.use((error, _req, res, _next) => {
    res.status(error.status ?? 500).json({ message: error.message });
  });
  const server = app.listen(0, '127.0.0.1');
  await once(server, 'listening');
  t.after(async () => {
    server.closeAllConnections();
    await new Promise(resolve => server.close(resolve));
    database.close();
  });

  async function request(path, { method = 'GET', user = 1, body, key } = {}) {
    const headers = { 'Content-Type': 'application/json', 'X-Test-User': String(user) };
    if (key) headers['Idempotency-Key'] = key;
    const response = await fetch(`http://127.0.0.1:${server.address().port}/bookings${path}`, {
      method,
      headers,
      body: body === undefined ? undefined : JSON.stringify(body),
    });
    return { status: response.status, body: response.status === 204 ? null : await response.json() };
  }

  return { current, checkout, request, database, pool };
}

test('availability rejects inactive properties and gives no dates for disabled rooms', async t => {
  const { current, request } = await bookingFixture(t);
  const dates = `&starts_on=${current}&months=1`;
  const disabled = await request('/availability?room_id=12' + dates);
  assert.equal(disabled.status, 200);
  assert.equal(disabled.body.available, false);
  assert.deepEqual(disabled.body.suggestions, []);

  const inactive = await request('/availability?room_id=13' + dates);
  assert.equal(inactive.status, 404);
});

test('availability excludes pending requests and suggests dates after every confirmed conflict', async t => {
  const { current, request } = await bookingFixture(t);
  const occupied = await request(`/availability?room_id=11&starts_on=${current}&months=1`);
  const lastCheckout = addMonths(current, 1);
  assert.equal(occupied.status, 200);
  assert.equal(occupied.body.available, false);
  assert.deepEqual(occupied.body.suggestions.map(suggestion => suggestion.starts_on), [
    lastCheckout,
    addDays(lastCheckout, 1),
    addDays(lastCheckout, 2),
  ]);

  const available = await request(`/availability?room_id=11&starts_on=${lastCheckout}&months=1`);
  assert.equal(available.status, 200);
  assert.equal(available.body.available, true);
});

test('tenants cannot cancel another booking or cancel one after the lease begins', async t => {
  const { request } = await bookingFixture(t);
  const otherBooking = await request('/41?version=2', { method: 'DELETE', user: 2 });
  assert.equal(otherBooking.status, 404);

  const activeBooking = await request('/41?version=2', { method: 'DELETE' });
  assert.equal(activeBooking.status, 409);
  assert.match(activeBooking.body.message, /sebelum tanggal mulai/);
});

test('an approved lease cannot be extended on its checkout day', async t => {
  const { request } = await bookingFixture(t);
  const result = await request('/44/extensions', { method: 'POST', body: { months: 1 } });
  assert.equal(result.status, 409);
  assert.match(result.body.message, /selama masa sewa aktif/);
});

test('the booking list scopes active and unreviewed leases to the signed-in tenant', async t => {
  const { database, request } = await bookingFixture(t);
  const active = await request('/?status=approved&lease=active');
  assert.equal(active.status, 200);
  assert.deepEqual(active.body.map(booking => booking.id), [41]);

  const anotherTenant = await request('/?lease=active', { user: 2 });
  assert.equal(anotherTenant.status, 200);
  assert.deepEqual(anotherTenant.body, []);

  const ended = await request('/?lease=ended');
  assert.equal(ended.status, 200);
  assert.deepEqual(ended.body.map(booking => booking.id), [44]);
  database.prepare('INSERT INTO ulasan (booking_id) VALUES (?)').run(44);
  assert.deepEqual((await request('/?lease=ended')).body, []);
});

test('booking retries are scoped to one tenant and create only one pending notification', async t => {
  const { current, database, request } = await bookingFixture(t);
  const form = { type_id: 11, starts_on: addMonths(current, 2), months: 1 };
  const submission = { method: 'POST', body: form, key: 'same-device-request' };
  const first = await request('/', submission);
  const retry = await request('/', submission);
  const anotherTenant = await request('/', { ...submission, user: 2 });
  assert.equal(first.status, 201);
  assert.equal(retry.status, 200);
  assert.equal(retry.body.id, first.body.id);
  assert.equal(anotherTenant.status, 201);
  assert.notEqual(anotherTenant.body.id, first.body.id);

  const changed = await request('/', {
    ...submission,
    body: { ...form, months: 2 },
  });
  assert.equal(changed.status, 409);
  const notifications = database.prepare(`SELECT user_id,entity_id,title
    FROM notifications WHERE module='booking' ORDER BY id`).all();
  assert.equal(notifications.length, 2);
  assert.deepEqual(notifications.map(({ user_id, entity_id, title }) => [user_id, entity_id, title]), [
    [1, first.body.id, 'Booking menunggu'],
    [2, anotherTenant.body.id, 'Booking menunggu'],
  ]);
  assert.equal(database.prepare('SELECT COUNT(*) AS total FROM fcm_outbox').get().total, 0);
});

test('changing a pending booking updates its date and version without duplicating its alert', async t => {
  const { current, database, request } = await bookingFixture(t);
  const created = await request('/', {
    method: 'POST',
    body: { type_id: 11, starts_on: addMonths(current, 2), months: 1 },
  });
  assert.equal(created.status, 201);
  const path = '/' + created.body.id;
  database.prepare('UPDATE booking_modul2 SET decision_due_at=?,decision_due_at_v2=NULL WHERE booking_id=?')
    .run('2000-01-01 00:00:00', created.body.id);
  const monthEnd = addDays(addMonths(current, 3), -1);
  const change = {
    method: 'PATCH',
    body: { starts_on: monthEnd, version: created.body.version },
  };
  const edited = await request(path, change);
  assert.equal(edited.status, 200);
  assert.equal(edited.body.starts_on, monthEnd);
  assert.equal(edited.body.ends_on, addMonths(monthEnd, 1));
  assert.equal(edited.body.version, created.body.version + 1);
  assert.equal((await request(path, change)).status, 409);
  const latest = database.prepare(`SELECT history,version,decision_due_at,decision_due_at_v2
    FROM booking_modul2 WHERE booking_id=?`).get(created.body.id);
  assert.equal(latest.version, edited.body.version);
  assert.equal(latest.decision_due_at, null);
  assert.ok(latest.decision_due_at_v2);
  assert.deepEqual(JSON.parse(latest.history).map(entry => entry.note),
    ['Pengajuan diterima. Ketersediaan kamar akan diperiksa.', 'Tanggal masuk diperbarui.']);
  assert.equal(database.prepare('SELECT COUNT(*) AS total FROM notifications WHERE entity_id=?').get(created.body.id).total, 1);
});

test('canceling a future legacy booking preserves history and tolerates request retries', async t => {
  const { database, request } = await bookingFixture(t);
  database.prepare('DELETE FROM booking_modul2 WHERE booking_id=?').run(43);

  const cancellation = { method: 'DELETE' };
  assert.equal((await request('/43?version=1', cancellation)).status, 409);
  assert.equal((await request('/43?version=0', cancellation)).status, 204);
  assert.equal((await request('/43?version=0', cancellation)).status, 204);

  assert.equal(database.prepare('SELECT status FROM booking WHERE id=43').get().status, 'dibatalkan');
  const metadata = database.prepare('SELECT history,version FROM booking_modul2 WHERE booking_id=43').get();
  const entries = JSON.parse(metadata.history);
  assert.equal(metadata.version, 1);
  assert.equal(entries.length, 1);
  assert.equal(entries[0].kind, 'cancelled');
  assert.equal(database.prepare('SELECT COUNT(*) AS total FROM notifications WHERE entity_id=43').get().total, 1);
  assert.equal(database.prepare('SELECT COUNT(*) AS total FROM fcm_outbox').get().total, 0);
});

test('canceling a pending extension allows a new request for the same room and period', async t => {
  const { checkout, database, request } = await bookingFixture(t);
  database.prepare("UPDATE booking SET status='dibatalkan' WHERE id=?").run(43);
  const form = { method: 'POST', body: { months: 2 } };
  const first = await request('/41/extensions', { ...form, key: 'initial-extension' });
  assert.equal(first.status, 201);
  assert.equal(first.body.extension_of, 41);
  assert.equal(first.body.starts_on, checkout);
  assert.equal(first.body.ends_on, addMonths(checkout, 2));
  assert.equal(first.body.type_id, 11);

  const duplicate = await request('/41/extensions', { ...form, key: 'concurrent-extension' });
  assert.equal(duplicate.status, 409);
  const cancellation = await request(`/${first.body.id}?version=0`, { method: 'DELETE' });
  assert.equal(cancellation.status, 204);
  const cancelledDeadline = database.prepare('SELECT decision_due_at_v2 FROM booking_modul2 WHERE booking_id=?');
  assert.equal(cancelledDeadline.get(first.body.id).decision_due_at_v2, null);

  const alternative = await request('/41/extensions', { ...form, key: 'replacement-extension' });
  assert.equal(alternative.status, 201);
  assert.notEqual(alternative.body.id, first.body.id);
  assert.equal(alternative.body.starts_on, checkout);
  assert.equal(alternative.body.extension_of, 41);
  assert.equal(database.prepare('SELECT tgl_selesai FROM booking WHERE id=41').get().tgl_selesai, checkout);
});

test('a room booked after an extension request causes rejection without a new bill', async t => {
  const { current, checkout, database, pool, request } = await bookingFixture(t);
  database.prepare("UPDATE booking SET status='dibatalkan' WHERE id=?").run(43);

  const extension = await request('/41/extensions', {
    method: 'POST',
    body: { months: 1 },
  });
  assert.equal(extension.status, 201);
  assert.equal(extension.body.starts_on, checkout);
  assert.equal(extension.body.status, 'pending');

  const competingBooking = { id: 42, type_id: 11 };
  const due = '2000-01-01 00:00:00';
  database.prepare('UPDATE booking_modul2 SET decision_due_at=? WHERE booking_id=?').run(due, competingBooking.id);
  database.prepare('UPDATE booking_modul2 SET decision_due_at_v2=? WHERE booking_id=?').run(due, extension.body.id);
  assert.deepEqual((await dueBookings(pool)).map(({ id }) => id), [competingBooking.id, extension.body.id]);

  const billed = [];
  const createBill = async (_connection, booking) => { billed.push(booking.id); };
  await decideBooking(pool, competingBooking, current, createBill);
  await decideBooking(pool, extension.body, current, createBill);

  const booking = database.prepare('SELECT status,alasan_penolakan FROM booking WHERE id=?');
  assert.equal(booking.get(competingBooking.id).status, 'disetujui');
  assert.equal(booking.get(extension.body.id).status, 'ditolak');
  assert.match(booking.get(extension.body.id).alasan_penolakan, /jadwal bentrok/i);
  assert.deepEqual(billed, [competingBooking.id]);

  const push = database.prepare(`SELECT n.user_id,n.title,n.event_key,o.status
    FROM fcm_outbox o JOIN notifications n ON n.id=o.notification_id
    WHERE n.module='booking' AND n.entity_id=?`).all(extension.body.id);
  assert.deepEqual(push.map(row => [row.user_id, row.title, row.event_key, row.status]), [
    [1, 'Perpanjangan sewa ditolak', `booking:${extension.body.id}:rejected`, 'pending'],
  ]);
});

test('a failed approval rolls back the decision and its push before a safe retry', async t => {
  const { current, database, pool, request } = await bookingFixture(t);
  const created = await request('/', {
    method: 'POST',
    body: { type_id: 11, starts_on: addMonths(current, 2), months: 1 },
  });
  assert.equal(created.status, 201);
  const id = created.body.id;
  database.prepare('UPDATE booking_modul2 SET decision_due_at_v2=? WHERE booking_id=?')
    .run('2000-01-01 00:00:00', id);
  const status = database.prepare('SELECT status FROM booking WHERE id=?');
  const decision = database.prepare('SELECT version,decision_due_at,decision_due_at_v2 FROM booking_modul2 WHERE booking_id=?');
  const alerts = database.prepare('SELECT event_key FROM notifications WHERE entity_id=? ORDER BY id');
  const queued = database.prepare('SELECT COUNT(*) AS total FROM fcm_outbox');

  await assert.rejects(decideBooking(pool, created.body, current, async () => {
    throw new Error('Tagihan belum bisa dibuat');
  }), /Tagihan belum bisa dibuat/);
  assert.equal(status.get(id).status, 'menunggu');
  assert.equal(decision.get(id).version, 0);
  assert.equal(decision.get(id).decision_due_at, null);
  assert.equal(decision.get(id).decision_due_at_v2, '2000-01-01 00:00:00');
  assert.deepEqual(alerts.all(id).map(row => row.event_key), [null]);
  assert.equal(queued.get().total, 0);

  let billed = 0;
  const createBill = async (_connection, booking) => {
    assert.equal(booking.id, id);
    billed++;
  };
  await decideBooking(pool, created.body, current, createBill);
  await decideBooking(pool, created.body, current, createBill);
  assert.equal(billed, 1);
  assert.equal(status.get(id).status, 'disetujui');
  assert.equal(decision.get(id).decision_due_at, null);
  assert.equal(decision.get(id).decision_due_at_v2, null);
  assert.deepEqual(alerts.all(id).map(row => row.event_key), [null, `booking:${id}:approved`]);
  assert.equal(queued.get().total, 1);
});

test('early checkout returns the room and enables reviews even on move-in day', async t => {
  const { current, checkout, database, pool, request } = await bookingFixture(t);
  const action = { method: 'POST', body: { version: 2 } };
  assert.equal((await request('/41/finish', { ...action, user: 2 })).status, 404);
  assert.equal((await request('/43/finish', action)).status, 409);
  assert.equal((await request('/42/finish', { ...action, user: 2, body: { version: 0 } })).status, 409);
  assert.equal((await request('/41/finish', { ...action, body: { version: 1 } })).status, 409);

  const before = await request('?lease=active');
  assert.ok(before.body.some(row => row.id === 41 && row.can_finish === true));
  assert.equal((await request('/41/finish', action)).status, 204);
  assert.equal((await request('/41/finish', action)).status, 204);

  const stored = database.prepare('SELECT status,tgl_selesai,checkout_on FROM booking WHERE id=41').get();
  assert.equal(stored.status, 'selesai');
  assert.equal(stored.tgl_selesai, checkout);
  assert.equal(stored.checkout_on, current);

  const metadata = database.prepare('SELECT version,history FROM booking_modul2 WHERE booking_id=41').get();
  assert.equal(metadata.version, 3);
  assert.deepEqual(JSON.parse(metadata.history).map(entry => entry.kind), ['selesai']);

  assert.ok(!(await request('?lease=active')).body.some(row => row.id === 41));
  const ended = (await request('?lease=ended')).body.find(row => row.id === 41);
  assert.equal(ended.ends_on, current);
  database.prepare('INSERT INTO ulasan VALUES (41)').run();
  assert.ok(!(await request('?lease=ended')).body.some(row => row.id === 41));

  database.prepare("UPDATE booking SET status='dibatalkan' WHERE id=43").run();
  const route = '/availability?room_id=11&starts_on=' + current + '&months=1';
  assert.equal((await request(route)).body.available, true);

  const replacement = await request('/', {
    method: 'POST', user: 2, body: { type_id: 11, starts_on: current, months: 1 },
  });
  assert.equal(replacement.status, 201);
  const newId = replacement.body.id;
  database.prepare('UPDATE booking_modul2 SET decision_due_at_v2=? WHERE booking_id=?')
    .run('2000-01-01 00:00:00', newId);
  const legacyCandidate = database.prepare(`SELECT m.booking_id FROM booking_modul2 m JOIN booking b ON b.id=m.booking_id
    WHERE m.booking_id=? AND b.status='menunggu' AND m.decision_due_at<=CURRENT_TIMESTAMP`).get(newId);
  assert.equal(legacyCandidate, undefined);
  const [candidate] = await dueBookings(pool);
  assert.equal(candidate.id, newId);
  await decideBooking(pool, candidate, current, async () => {});
  const approved = await request('/?status=approved', { user: 2 });
  assert.equal(approved.status, 200);
  assert.ok(approved.body.some(booking => booking.id === newId));
});
