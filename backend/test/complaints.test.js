import test from 'node:test';
import assert from 'node:assert/strict';
import { once } from 'node:events';
import { DatabaseSync } from 'node:sqlite';
import express from 'express';
import { complaintRoutes } from '../src/modules/complaints/routes.js';
import { secondsFromNowSql } from '../src/db/index.js';

async function fixture(t) {
  const database = new DatabaseSync(':memory:');
  database.function('IF', (condition, whenTrue, whenFalse) => condition ? whenTrue : whenFalse);
  database.exec(`
    CREATE TABLE users (id INTEGER PRIMARY KEY, nama TEXT);
    CREATE TABLE kos (id INTEGER PRIMARY KEY, nama TEXT);
    CREATE TABLE kamar (id INTEGER PRIMARY KEY, kos_id INTEGER, nomor TEXT);
    CREATE TABLE booking (
      id INTEGER PRIMARY KEY, kamar_id INTEGER, user_id INTEGER, status TEXT,
      tgl_mulai TEXT, tgl_selesai TEXT
    );
    CREATE TABLE komplain (
      id INTEGER PRIMARY KEY, user_id INTEGER, booking_id INTEGER, kategori TEXT, kategori_detail TEXT,
      deskripsi TEXT, status TEXT, dikonfirmasi INTEGER, tgl_konfirmasi TEXT,
      rating_penanganan INTEGER, komentar_penanganan TEXT, created_at TEXT, process_after TEXT
    );
    CREATE TABLE komplain_foto (id INTEGER PRIMARY KEY, komplain_id INTEGER, photo BLOB);
    CREATE TABLE komplain_log (
      id INTEGER PRIMARY KEY AUTOINCREMENT, komplain_id INTEGER, status TEXT, catatan TEXT,
      created_at TEXT DEFAULT CURRENT_TIMESTAMP
    );
    CREATE TABLE notifications (
      id INTEGER PRIMARY KEY AUTOINCREMENT, user_id INTEGER, module TEXT, entity_id INTEGER,
      title TEXT, message TEXT, event_key TEXT UNIQUE, created_at TEXT
    );
    CREATE TABLE fcm_outbox (
      id INTEGER PRIMARY KEY AUTOINCREMENT, notification_id INTEGER UNIQUE,
      status TEXT, attempts INTEGER, next_attempt_at TEXT,
      last_error_code TEXT, processing_started_at TEXT, created_at TEXT, sent_at TEXT
    );
    INSERT INTO users VALUES (1,'Penyewa satu'),(2,'Penyewa dua');
    INSERT INTO kos VALUES (1,'Kos Dahlia');
    INSERT INTO kamar VALUES (1,1,'A-03');
    INSERT INTO booking VALUES (1,1,1,'disetujui','2026-01-01','2027-01-01');
    INSERT INTO komplain VALUES
      (7,1,1,'air','Air & pipa','Keran bocor','selesai',0,NULL,NULL,NULL,CURRENT_TIMESTAMP,NULL);
  `);
  const connection = {
    async query() {},
    async beginTransaction() { database.exec('BEGIN'); },
    async commit() { database.exec('COMMIT'); },
    async rollback() { database.exec('ROLLBACK'); },
    release() {},
    async execute(statement, params = []) {
      const query = database.prepare(statement
        .replace(/\s+FOR UPDATE\b/g, '')
        .replaceAll(secondsFromNowSql, "datetime('now', '+' || CAST(? AS TEXT) || ' seconds')")
        .replaceAll('ON DUPLICATE KEY UPDATE id=id', 'ON CONFLICT DO NOTHING')
        .replaceAll('ON DUPLICATE KEY UPDATE notification_id=notification_id', 'ON CONFLICT(notification_id) DO NOTHING')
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
  app.use('/complaints', complaintRoutes(pool, { delay: 30 }, () => '2026-12-12'));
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
    const response = await fetch(`http://127.0.0.1:${server.address().port}/complaints${path}`, {
      method,
      headers: { 'Content-Type': 'application/json', 'X-Test-User': String(user) },
      body: body === undefined ? undefined : JSON.stringify(body),
    });
    return { status: response.status, data: response.status === 204 ? null : await response.json() };
  };
  return { database, request };
}

test('reporting incomplete work returns a ready complaint to processing and records its reason', async t => {
  const { database, request } = await fixture(t);
  const result = await request('/7/not-resolved', {
    method: 'POST',
    body: { reason: 'Keran masih bocor' },
  });

  assert.equal(result.status, 204);
  const complaint = database.prepare('SELECT status,process_after FROM komplain WHERE id=7').get();
  assert.equal(complaint.status, 'diproses');
  assert.ok(complaint.process_after);
  const log = database.prepare('SELECT status,catatan FROM komplain_log WHERE komplain_id=7').get();
  assert.equal(log.status, 'diproses');
  assert.equal(log.catatan, 'Penyewa melaporkan perbaikan belum tuntas: Keran masih bocor');
});

test('reporting incomplete work requires a ready complaint, its owner, and a reason', async t => {
  const { database, request } = await fixture(t);
  assert.equal((await request('/7/not-resolved', { method: 'POST', user: 2, body: { reason: 'Belum beres' } })).status, 404);
  assert.equal((await request('/7/not-resolved', { method: 'POST', body: { reason: '   ' } })).status, 422);

  database.prepare("UPDATE komplain SET status='diproses' WHERE id=7").run();
  const notReady = await request('/7/not-resolved', {
    method: 'POST',
    body: { reason: 'Masih ada kendala' },
  });
  assert.equal(notReady.status, 409);
  assert.equal(database.prepare('SELECT COUNT(*) AS count FROM komplain_log').get().count, 0);
});

test('creating a duplicate complaint is rejected while the matching complaint is active', async t => {
  const { database, request } = await fixture(t);
  database.prepare("UPDATE komplain SET status='diproses' WHERE id=7").run();

  const result = await request('/', {
    method: 'POST',
    body: { booking_id: 1, category: 'Air & pipa', description: '  KERAN BOCOR  ' },
  });

  assert.equal(result.status, 409);
  assert.equal(result.data.error.message, 'Komplain serupa masih dalam penanganan. Periksa komplain yang sedang berjalan.');
  assert.equal(database.prepare('SELECT COUNT(*) AS count FROM komplain').get().count, 1);
});

test('a completed complaint does not block a new matching complaint', async t => {
  const { database, request } = await fixture(t);

  const result = await request('/', {
    method: 'POST',
    body: { booking_id: 1, category: 'Air & pipa', description: 'Keran bocor' },
  });

  assert.equal(result.status, 201);
  assert.equal(result.data.description, 'Keran bocor');
  assert.equal(database.prepare('SELECT COUNT(*) AS count FROM komplain').get().count, 2);
});
