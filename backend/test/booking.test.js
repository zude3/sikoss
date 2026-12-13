import assert from 'node:assert/strict';
import { once } from 'node:events';
import { DatabaseSync } from 'node:sqlite';
import test from 'node:test';
import express from 'express';
import { addDays, addMonths, today } from '../src/modules/booking/calendar.js';
import { bookingRoutes } from '../src/modules/booking/routes.js';

async function bookingFixture(t) {
  const database = new DatabaseSync(':memory:');
  const timeZone = 'Asia/Jakarta';
  const current = today(timeZone);
  database.function('JSON_UNQUOTE', value => value);
  database.exec(`
    CREATE TABLE kos (id INTEGER PRIMARY KEY, aktif INTEGER NOT NULL);
    CREATE TABLE kamar (id INTEGER PRIMARY KEY, kos_id INTEGER, harga INTEGER, tersedia INTEGER);
    CREATE TABLE booking (
      id INTEGER PRIMARY KEY, user_id INTEGER, kamar_id INTEGER, durasi_bulan INTEGER,
      status TEXT, tgl_mulai TEXT, tgl_selesai TEXT
    );
    CREATE TABLE booking_modul2 (
      booking_id INTEGER PRIMARY KEY, version INTEGER, monthly_price INTEGER, history TEXT
    );
    INSERT INTO kos VALUES (1,1),(2,0);
    INSERT INTO kamar VALUES (11,1,900000,1),(12,1,900000,0),(13,2,900000,1);
  `);
  const insertBooking = database.prepare('INSERT INTO booking VALUES (?, ?, 11, 1, ?, ?, ?)');
  const checkout = addDays(current, 5);
  insertBooking.run(41, 1, 'disetujui', current, checkout);
  insertBooking.run(42, 2, 'menunggu', checkout, addMonths(checkout, 1));
  insertBooking.run(43, 1, 'disetujui', addDays(current, 8), addMonths(current, 1));
  insertBooking.run(44, 1, 'disetujui', addMonths(current, -1), current);
  database.exec("INSERT INTO booking_modul2 VALUES (41,2,900000,'[]'),(43,2,900000,'[]'),(44,1,900000,'[]')");

  const connection = {
    async query() {},
    async beginTransaction() { database.exec('BEGIN'); },
    async commit() { database.exec('COMMIT'); },
    async rollback() { database.exec('ROLLBACK'); },
    release() {},
    async execute(statement, parameters = []) {
      assert.match(statement, /^\s*SELECT\b/i, 'These scenarios must not write to the database');
      const query = database.prepare(statement.replace(/\s+FOR UPDATE\b/g, ''));
      return [query.all(...parameters)];
    },
  };
  const app = express();
  app.use(express.json());
  app.use((req, _res, next) => {
    req.user = { id: Number(req.get('X-Test-User') ?? 1) };
    next();
  });
  app.use('/bookings', bookingRoutes({
    execute: connection.execute,
    async getConnection() { return connection; },
  }, { timeZone }));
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

  async function request(path, { method = 'GET', user = 1, body } = {}) {
    const response = await fetch(`http://127.0.0.1:${server.address().port}/bookings${path}`, {
      method,
      headers: { 'Content-Type': 'application/json', 'X-Test-User': String(user) },
      body: body === undefined ? undefined : JSON.stringify(body),
    });
    return { status: response.status, body: await response.json() };
  }

  return { current, checkout, request };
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
