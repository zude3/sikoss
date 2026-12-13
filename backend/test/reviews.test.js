import test from 'node:test';
import assert from 'node:assert/strict';
import { once } from 'node:events';
import { DatabaseSync } from 'node:sqlite';
import express from 'express';
import { reviewRoutes } from '../src/modules/reviews/routes.js';

const originalComment = 'Kos nyaman dan WiFi cepat.';
const duplicateMessage = 'Kamu sudah pernah mengirim ulasan yang sama untuk kos ini.';

async function fixture(t) {
  // Execute route queries locally; this adapter does not test TiDB row locking.
  const database = new DatabaseSync(':memory:');
  database.function('LOCATE', (needle, value) => value == null ? null : value.indexOf(needle) + 1);
  database.exec(`
    CREATE TABLE users (id INTEGER PRIMARY KEY, nama TEXT);
    CREATE TABLE kos (id INTEGER PRIMARY KEY, nama TEXT, aktif INTEGER);
    CREATE TABLE kamar (id INTEGER PRIMARY KEY, kos_id INTEGER);
    CREATE TABLE booking (id INTEGER PRIMARY KEY, kamar_id INTEGER, user_id INTEGER, status TEXT, tgl_selesai TEXT, checkout_on TEXT);
    CREATE TABLE ulasan (
      id INTEGER PRIMARY KEY AUTOINCREMENT, booking_id INTEGER UNIQUE, user_id INTEGER, kos_id INTEGER,
      rating INTEGER, komentar TEXT, created_at TEXT DEFAULT '2026-12-10 08:00:00',
      updated_at TEXT DEFAULT '2026-12-10 08:00:00'
    );
    CREATE TABLE ulasan_foto (id INTEGER PRIMARY KEY, ulasan_id INTEGER, path TEXT, mime TEXT, photo BLOB);
    INSERT INTO users VALUES (1,'Penyewa satu'),(2,'Penyewa dua');
    INSERT INTO kos VALUES (1,'Kos Dahlia',1),(2,'Kos Melati',1);
    INSERT INTO kamar VALUES (1,1),(2,2);
    INSERT INTO booking (id,kamar_id,user_id,status,tgl_selesai) VALUES
      (1,1,1,'selesai','2026-12-01'),(2,1,1,'selesai','2026-12-02'),
      (3,1,1,'selesai','2026-12-03'),(5,1,2,'selesai','2026-12-01'),
      (6,2,1,'selesai','2026-12-01'),(7,1,1,'disetujui','2027-01-01'),
      (8,1,2,'selesai','2026-12-02');
  `);
  const addReview = (booking, user, property, rating, comment) => Number(database.prepare(
    'INSERT INTO ulasan (booking_id,user_id,kos_id,rating,komentar) VALUES (?,?,?,?,?)',
  ).run(booking, user, property, rating, comment).lastInsertRowid);
  addReview(1, 1, 1, 4, originalComment);
  addReview(5, 2, 1, 5, 'Lingkungan tenang dan nyaman.');

  const connection = {
    async query() {},
    async beginTransaction() { database.exec('BEGIN'); },
    async commit() { database.exec('COMMIT'); },
    async rollback() { database.exec('ROLLBACK'); },
    release() {},
    async execute(statement, params = []) {
      const query = database.prepare(statement.replace(/\s+FOR UPDATE\b/g, '')
        .replaceAll('UTC_TIMESTAMP(3)', 'CURRENT_TIMESTAMP'));
      if (/^\s*SELECT\b/i.test(statement)) return [query.all(...params)];
      const result = query.run(...params);
      return [{ affectedRows: Number(result.changes), insertId: Number(result.lastInsertRowid) }];
    },
  };
  const pool = { execute: connection.execute, async getConnection() { return connection; } };
  const app = express();
  app.use(express.json());
  app.use((req, res, next) => {
    req.user = { id: Number(req.get('X-Test-User') || 1) };
    next();
  });
  app.use('/reviews', reviewRoutes(pool, () => '2026-12-12'));
  app.use((error, req, res, next) => {
    res.status(error.status || 500).json({ error: { message: error.message } });
  });
  const server = app.listen(0, '127.0.0.1');
  await once(server, 'listening');
  t.after(async () => {
    server.closeAllConnections();
    await new Promise(resolve => server.close(resolve));
    database.close();
  });
  const request = async (path, { method = 'GET', user = 1, body } = {}) => {
    const response = await fetch(`http://127.0.0.1:${server.address().port}/reviews${path}`, {
      method,
      headers: { 'Content-Type': 'application/json', 'X-Test-User': String(user) },
      body: body === undefined ? undefined : JSON.stringify(body),
    });
    return { status: response.status, data: response.status === 204 ? null : await response.json() };
  };
  return { database, request, addReview };
}

test('search ignores letter case and preserves the full property rating summary', async t => {
  const { request } = await fixture(t);
  const result = await request('/property/1?q=%20WIFI%20');
  assert.equal(result.status, 200);
  assert.deepEqual(result.data.reviews.map(review => review.id), [1]);
  assert.equal(result.data.total, 2);
  assert.equal(result.data.rating, 4.5);
  assert.deepEqual(result.data.counts, [0, 0, 0, 1, 1]);
});

test('search combines with stars and both rating sort directions', async t => {
  const { request, addReview } = await fixture(t);
  const second = addReview(2, 1, 1, 5, 'WiFi stabil, kamar bersih.');
  for (const [sort, expected] of [['highest', [second, 1]], ['lowest', [1, second]]]) {
    const result = await request('/property/1?q=wifi&sort=' + sort);
    assert.deepEqual(result.data.reviews.map(review => review.id), expected);
  }
  const filtered = await request('/property/1?q=wifi&stars=4&sort=highest');
  assert.deepEqual(filtered.data.reviews.map(review => review.id), [1]);
});

test('search treats wildcard and SQL characters as literal text', async t => {
  const { request, addReview } = await fixture(t);
  const percent = addReview(2, 1, 1, 5, 'Diskon 50% dengan WiFi stabil.');
  const result = await request('/property/1?' + new URLSearchParams({ q: '%' }));
  assert.deepEqual(result.data.reviews.map(review => review.id), [percent]);
  for (const q of ['_', "' OR 1=1 --", 'tidak ditemukan']) {
    const empty = await request('/property/1?' + new URLSearchParams({ q }));
    assert.equal(empty.status, 200);
    assert.deepEqual(empty.data.reviews, []);
  }
});

test('empty search restores all reviews and long search is rejected', async t => {
  const { request } = await fixture(t);
  const result = await request('/property/1?q=%20%20');
  assert.equal(result.data.reviews.length, 2);
  const invalid = await request('/property/1?q=' + 'a'.repeat(101));
  assert.equal(invalid.status, 422);
});

test('create rejects duplicate text across bookings after normalizing spaces and case', async t => {
  const { database, request } = await fixture(t);
  const result = await request('/', {
    method: 'POST', body: { booking_id: 2, stars: 5, comment: '  KOS  nyaman dan\n WIFI cepat.  ' },
  });
  assert.equal(result.status, 409);
  assert.equal(result.data.error.message, duplicateMessage);
  assert.equal(database.prepare('SELECT COUNT(*) AS total FROM ulasan').get().total, 2);
});

test('create accepts a different experience for the same property', async t => {
  const { request } = await fixture(t);
  const result = await request('/', {
    method: 'POST', body: { booking_id: 2, stars: 3, comment: 'Koneksi internet sering terputus.' },
  });
  assert.equal(result.status, 201);
  assert.equal(result.data.comment, 'Koneksi internet sering terputus.');
});

test('duplicate checks allow matching comments from another user', async t => {
  const { request } = await fixture(t);
  const result = await request('/', {
    method: 'POST', user: 2, body: { booking_id: 8, stars: 4, comment: originalComment },
  });
  assert.equal(result.status, 201);
});

test('duplicate checks allow matching comments for a different property', async t => {
  const { request } = await fixture(t);
  const result = await request('/', {
    method: 'POST', body: { booking_id: 6, stars: 4, comment: originalComment },
  });
  assert.equal(result.status, 201);
  assert.equal(result.data.property_id, 2);
});

test('edit can retain its own comment while changing the rating', async t => {
  const { database, request } = await fixture(t);
  const result = await request('/1', { method: 'PATCH', body: { stars: 5, comment: originalComment } });
  assert.equal(result.status, 204);
  assert.equal(database.prepare('SELECT rating FROM ulasan WHERE id=1').get().rating, 5);
});

test('edit rejects a duplicate and leaves the previous review and photo intact', async t => {
  const { database, request, addReview } = await fixture(t);
  const comment = 'Kamar bersih dan nyaman.';
  const reviewId = addReview(2, 1, 1, 3, comment);
  database.prepare("INSERT INTO ulasan_foto (ulasan_id,photo) VALUES (?,X'01')").run(reviewId);
  const result = await request('/' + reviewId, {
    method: 'PATCH', body: { stars: 5, comment: originalComment.toUpperCase(), remove_photo: 'true' },
  });
  assert.equal(result.status, 409);
  assert.equal(result.data.error.message, duplicateMessage);
  const saved = database.prepare('SELECT rating,komentar FROM ulasan WHERE id=?').get(reviewId);
  assert.equal(saved.rating, 3);
  assert.equal(saved.komentar, comment);
  assert.equal(database.prepare('SELECT COUNT(*) AS total FROM ulasan_foto WHERE ulasan_id=?').get(reviewId).total, 1);
});

test('edit cannot modify another users review', async t => {
  const { request } = await fixture(t);
  const result = await request('/2', { method: 'PATCH', body: { stars: 5, comment: originalComment } });
  assert.equal(result.status, 404);
});

test('existing booking and lease eligibility checks remain enforced', async t => {
  const { request } = await fixture(t);
  const existing = await request('/', {
    method: 'POST', body: { booking_id: 1, stars: 4, comment: 'Komentar baru untuk booking lama.' },
  });
  assert.equal(existing.status, 409);
  assert.equal(existing.data.error.message, 'Booking ini sudah diulas.');
  const unfinished = await request('/', {
    method: 'POST', body: { booking_id: 7, stars: 4, comment: originalComment },
  });
  assert.equal(unfinished.status, 409);
  assert.equal(unfinished.data.error.message, 'Ulasan tersedia setelah masa sewa berakhir.');
});

test('a tenant can review a completed checkout before the original lease end', async t => {
  const { database, request } = await fixture(t);
  database.prepare("UPDATE booking SET status='selesai',checkout_on='2026-12-12' WHERE id=7").run();
  const form = { booking_id: 7, stars: 5, comment: 'Sewa sudah saya akhiri lebih awal.' };
  assert.equal((await request('/', { method: 'POST', user: 2, body: form })).status, 409);
  const saved = await request('/', { method: 'POST', body: form });
  assert.equal(saved.status, 201);
  assert.equal(saved.data.booking_id, 7);
  assert.equal(saved.data.stars, 5);
  assert.equal((await request('/', { method: 'POST', body: form })).status, 409);
});

test('comparison calculates both property summaries and differences in selection order', async t => {
  const { request, addReview } = await fixture(t);
  addReview(6, 1, 2, 2, 'Internet sering terputus.');
  const result = await request('/compare?first=2&second=1');
  assert.equal(result.status, 200);
  assert.deepEqual(result.data, {
    properties: [
      { id: 2, name: 'Kos Melati', counts: [0, 1, 0, 0, 0], total: 1,
        rating: 2, positive_count: 0, positive_percentage: 0 },
      { id: 1, name: 'Kos Dahlia', counts: [0, 0, 0, 1, 1], total: 2,
        rating: 4.5, positive_count: 2, positive_percentage: 100 },
    ],
    comparable: true, higher_rated_property_id: 1,
    rating_difference: 2.5, positive_percentage_difference: 100,
  });
});

test('comparison includes all reviews beyond the review list limit', async t => {
  const { request, addReview } = await fixture(t);
  for (let index = 0; index < 101; index++) {
    addReview(1000 + index, 1, 1, 1, 'Keluhan penyewa ' + index);
  }
  addReview(6, 1, 2, 3, 'Pengalaman cukup nyaman.');
  const { data } = await request('/compare?first=1&second=2');
  assert.equal(data.properties[0].total, 103);
  assert.deepEqual(data.properties[0].counts, [101, 0, 0, 1, 1]);
  assert.equal(data.properties[0].rating, 1.07);
  assert.equal(data.properties[0].positive_count, 2);
  assert.equal(data.properties[0].positive_percentage, 1.9);
  assert.equal(data.higher_rated_property_id, 2);
  assert.equal(data.rating_difference, 1.93);
  assert.equal(data.positive_percentage_difference, 1.9);
});

test('comparison preserves empty ratings instead of treating missing reviews as zero', async t => {
  const { request, database } = await fixture(t);
  for (const bothEmpty of [false, true]) {
    if (bothEmpty) database.exec('DELETE FROM ulasan');
    const result = await request('/compare?first=1&second=2');
    assert.equal(result.status, 200);
    assert.equal(result.data.comparable, false);
    assert.equal(result.data.higher_rated_property_id, null);
    assert.equal(result.data.rating_difference, null);
    assert.equal(result.data.positive_percentage_difference, null);
    assert.deepEqual(result.data.properties[1], {
      id: 2, name: 'Kos Melati', counts: [0, 0, 0, 0, 0], total: 0,
      rating: null, positive_count: 0, positive_percentage: null,
    });
    if (bothEmpty) assert.equal(result.data.properties[0].rating, null);
  }
});

test('equal average ratings stay tied even when positive review percentages differ', async t => {
  const { request, addReview } = await fixture(t);
  for (const [index, rating] of [3, 5, 5, 5].entries()) {
    addReview(100 + index, 1, 2, rating, 'Pengalaman penyewa ' + index);
  }
  const { data } = await request('/compare?first=1&second=2');
  assert.equal(data.comparable, true);
  assert.equal(data.properties[0].rating, 4.5);
  assert.equal(data.properties[1].rating, 4.5);
  assert.equal(data.higher_rated_property_id, null);
  assert.equal(data.rating_difference, 0);
  assert.equal(data.positive_percentage_difference, 25);
});

test('comparison rejects duplicate choices and invalid or missing identifiers', async t => {
  const { request } = await fixture(t);
  const duplicate = await request('/compare?first=1&second=1');
  assert.equal(duplicate.status, 422);
  assert.equal(duplicate.data.error.message, 'Pilih dua kos yang berbeda.');
  for (const query of [
    '', '?first=1', '?first=0&second=2', '?first=1.5&second=2',
    '?first=invalid&second=2', '?first=1&first=2&second=2', '?first=4294967296&second=2',
  ]) {
    assert.equal((await request('/compare' + query)).status, 422, query);
  }
});

test('comparison excludes missing and inactive properties', async t => {
  const { request, database } = await fixture(t);
  assert.equal((await request('/compare?first=1&second=999')).status, 404);
  database.exec('UPDATE kos SET aktif=0 WHERE id=2');
  assert.equal((await request('/compare?first=1&second=2')).status, 404);
});

test('comparison refresh reflects review creation, changes, and deletion', async t => {
  const { request } = await fixture(t);
  const created = await request('/', {
    method: 'POST', body: { booking_id: 6, stars: 4, comment: 'Kamar bersih dan cukup nyaman.' },
  });
  assert.equal(created.status, 201);
  const reviewId = created.data.id;
  assert.equal((await request('/compare?first=1&second=2')).data.higher_rated_property_id, 1);
  const changed = await request('/' + reviewId, {
    method: 'PATCH', body: { stars: 5, comment: 'Kamar bersih dan cukup nyaman.' },
  });
  assert.equal(changed.status, 204);
  assert.equal((await request('/compare?first=1&second=2')).data.higher_rated_property_id, 2);
  assert.equal((await request('/' + reviewId, { method: 'DELETE' })).status, 204);
  assert.equal((await request('/compare?first=1&second=2')).data.comparable, false);
});
