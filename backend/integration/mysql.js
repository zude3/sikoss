import assert from 'node:assert/strict';
import test from 'node:test';
import { once } from 'node:events';
import { createApp } from '../src/app.js';
import { config } from '../src/config.js';
import { createPool, sql } from '../src/db/index.js';
import { decideBooking } from '../src/modules/booking/routes.js';
import { addDays, today } from '../src/modules/booking/calendar.js';
import { ensureBills } from '../src/modules/billing/routes.js';
import { runJobs } from '../src/jobs.js';

const png = Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/TF0AAAAASUVORK5CYII=', 'base64');

function upload(fields = {}, includePhoto = true) {
  const data = new FormData();
  for (const [key, value] of Object.entries(fields)) data.set(key, String(value));
  if (includePhoto) data.set('photo', new Blob([png], { type: 'image/png' }), 'demo.png');
  return data;
}

test('five SiKos modules, ownership, and concurrent assignment on MySQL', async t => {
  assert.match(process.env.DB_NAME ?? '', /^sikos_test(?:_[a-z0-9]+)?$/, 'Use a fresh seeded sikos_test database.');
  const cfg = config();
  assert.equal(cfg.demo, true);
  const db = createPool();
  const server = createApp(db, cfg).listen(0, '127.0.0.1');
  t.after(async () => {
    await new Promise(resolve => server.close(resolve));
    await db.end();
  });
  await once(server, 'listening');
  const base = 'http://127.0.0.1:' + server.address().port;
  async function call(path, { method = 'GET', body, token, status = 200 } = {}) {
    const headers = {};
    if (token) headers.Authorization = 'Bearer ' + token;
    if (body && !(body instanceof FormData)) {
      headers['Content-Type'] = 'application/json';
      body = JSON.stringify(body);
    }
    const response = await fetch(base + path, { method, headers, body });
    const payload = response.status === 204 ? null : await response.json();
    assert.equal(response.status, status, method + ' ' + path + ': ' + JSON.stringify(payload));
    return payload;
  }
  assert.equal((await call('/health')).ok, true);
  await call('/api/bookings', { status: 401 });
  const password = 'SiKos-Demo-2026';
  const raka = await call('/api/auth/login', { method: 'POST', body: { email: 'raka@sikos.test', password } });
  const dinda = await call('/api/auth/login', { method: 'POST', body: { email: 'dinda@sikos.test', password } });
  cfg.billingSimulationUsers = [raka.user.id, dinda.user.id];
  const settings = { token: raka.token };
  const other = { token: dinda.token };
  const current = today(cfg.timeZone);

  await t.test('M1 searches, edits history, toggles a reminder, and receives availability notification', async () => {
    const catalog = await call('/api/catalog/properties', settings);
    assert.equal(catalog.length, 100);
    const result = await call('/api/catalog/properties?q=Kos%20Sela&facilities=Wi-Fi&record=1', settings);
    assert.equal(result[0].id, 1001);
    const history = (await call('/api/catalog/history', settings))[0];
    await call('/api/catalog/history/' + history.id, { ...other, method: 'PATCH', status: 404, body: { keyword: 'Tidak boleh' } });
    await call('/api/catalog/history/' + history.id, { ...settings, method: 'PATCH', status: 204, body: { keyword: 'Seturan' } });
    assert.equal((await call('/api/catalog/history', settings))[0].keyword, 'Seturan');
    await call('/api/catalog/favorites/1001', { ...settings, method: 'PUT', status: 204, body: { alerts: false } });
    assert.equal((await call('/api/catalog/favorites', settings))[0].favorite_alerts, 0);
    await call('/api/catalog/favorites/1001', { ...settings, method: 'PUT', status: 204, body: { alerts: true } });
    async function availabilityAlerts() {
      return (await call('/api/notifications', settings)).filter(row =>
        row.module === 'catalog' && row.entity_id === 1001).length;
    }

    const count = await availabilityAlerts();
    for (let cycle = 1; cycle <= 2; cycle++) {
      await sql(db, 'UPDATE kamar SET tersedia=0 WHERE kos_id=?', [1001]);
      await runJobs(db, cfg);
      await sql(db, 'UPDATE kamar SET tersedia=1 WHERE kos_id=?', [1001]);
      await runJobs(db, cfg);
      assert.equal(await availabilityAlerts(), count + cycle);

      await sql(db, 'UPDATE favorit SET was_available=0 WHERE user_id=? AND kos_id=?', [raka.user.id, 1001]);
      await runJobs(db, cfg);
      assert.equal(await availabilityAlerts(), count + cycle);
    }
  });

  let winner;
  let winnerSettings;
  await t.test('M2 serializes overlapping bookings and retains a cancelled request', async () => {
    const input = { type_id: 2003, starts_on: addDays(current, 10), months: 1 };
    const first = await call('/api/bookings', { ...settings, method: 'POST', body: input, status: 201 });
    const second = await call('/api/bookings', { ...other, method: 'POST', body: input, status: 201 });
    await call('/api/bookings/' + first.id, { ...other, status: 404 });
    await sql(db, 'UPDATE booking_modul2 SET decision_due_at_v2=UTC_TIMESTAMP(3) WHERE booking_id IN (?,?)', [first.id, second.id]);
    await Promise.all([first, second].map(row => decideBooking(db, row, current, ensureBills)));
    const a = await call('/api/bookings/' + first.id, settings);
    const b = await call('/api/bookings/' + second.id, other);
    assert.deepEqual([a.status, b.status].sort(), ['approved', 'rejected']);
    winner = a.status === 'approved' ? a : b;
    winnerSettings = a.status === 'approved' ? settings : other;
    await call('/api/bookings/' + winner.id, { ...winnerSettings, method: 'DELETE', status: 409 });
    const pending = await call('/api/bookings', { ...settings, method: 'POST', body: { ...input, type_id: 2004 }, status: 201 });
    await call('/api/bookings/' + pending.id, { ...settings, method: 'PATCH', body: { starts_on: addDays(current, 11) } });
    await call('/api/bookings/' + pending.id, { ...settings, method: 'DELETE', status: 204 });
    const cancelled = await call('/api/bookings/' + pending.id, settings);
    assert.equal(cancelled.status, 'cancelled');
    assert.equal(cancelled.timeline[0].status, 'cancelled');
  });

  await t.test('M3 rejects a proof, accepts a second attempt, and locks paid bills', async () => {
    let bills = (await call('/api/bills', winnerSettings)).filter(row => row.booking_id === winner.id);
    assert.equal(bills.length, 1);
    const url = '/api/bills/' + bills[0].id;
    for (const expected of ['rejected', 'accepted']) {
      await call(url + '/proof', { ...winnerSettings, method: 'PUT', body: upload(), status: 204 });
      assert.equal((await call(url, winnerSettings)).status, 'verifying');
      await sql(db, 'UPDATE bukti_pembayaran SET process_after=UTC_TIMESTAMP(3) WHERE tagihan_id=?', [bills[0].id]);
      await runJobs(db, cfg);
      const bill = await call(url, winnerSettings);
      assert.equal(bill.proof_status, expected);
      if (expected === 'rejected') assert.ok(bill.proof_reason);
    }
    assert.equal((await call(url, winnerSettings)).status, 'paid');
    await call(url + '/proof', { ...winnerSettings, method: 'DELETE', status: 409 });
    bills = (await call('/api/bills', winnerSettings)).filter(row => row.booking_id === winner.id);
    assert.equal(bills.length, 1);
  });

  await t.test('M4 permits edits only before processing and accepts one score after confirmation', async () => {
    const complaint = await call('/api/complaints', { ...settings, method: 'POST', status: 201,
      body: upload({ booking_id: 900001, category: 'Air & pipa', description: 'Keran kamar bocor.' }) });
    const url = '/api/complaints/' + complaint.id;
    await call(url, { ...settings, method: 'PATCH', status: 204,
      body: upload({ category: 'Air & pipa', description: 'Keran kamar terus bocor.' }, false) });
    await sql(db, 'UPDATE komplain SET process_after=UTC_TIMESTAMP(3) WHERE id=?', [complaint.id]);
    await runJobs(db, cfg);
    assert.equal((await call(url, settings)).status, 'processing');
    await call(url, { ...settings, method: 'DELETE', status: 409 });
    await sql(db, 'UPDATE komplain SET process_after=UTC_TIMESTAMP(3) WHERE id=?', [complaint.id]);
    await runJobs(db, cfg);
    await call(url + '/confirm', { ...settings, method: 'POST', status: 204 });
    await call(url + '/rating', { ...settings, method: 'POST', status: 204, body: { stars: 4 } });
    await call(url + '/rating', { ...settings, method: 'POST', status: 409, body: { stars: 3 } });
    const resolved = await call(url, settings);
    assert.equal(resolved.status, 'done');
    assert.equal(resolved.handling_rating, 4);
    assert.match(resolved.timeline[0].note, /mengonfirmasi/);
    await call(url, { ...other, status: 404 });
  });

  await t.test('M5 rejects active or duplicate reviews and refreshes the M1 rating', async () => {
    await call('/api/reviews', { ...settings, method: 'POST', status: 409,
      body: upload({ booking_id: 900001, stars: 3, comment: 'Sewa masih aktif.' }, false) });
    const review = await call('/api/reviews', { ...settings, method: 'POST', status: 201,
      body: upload({ booking_id: 900002, stars: 4, comment: 'Kamarnya rapi.' }) });
    await call('/api/reviews', { ...settings, method: 'POST', status: 409,
      body: upload({ booking_id: 900002, stars: 4, comment: 'Pengajuan ganda.' }, false) });
    const url = '/api/reviews/' + review.id;
    await call(url, { ...other, method: 'DELETE', status: 404 });
    await call(url, { ...settings, method: 'PATCH', status: 204, body: upload({ stars: 5, comment: 'Kamarnya bersih.' }, false) });
    assert.equal((await call('/api/catalog/properties/1002', settings)).rating, 5);
    await call(url, { ...settings, method: 'DELETE', status: 204 });
    assert.equal((await call('/api/catalog/properties/1002', settings)).rating, null);
  });
});
