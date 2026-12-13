import test from 'node:test';
import assert from 'node:assert/strict';
import { once } from 'node:events';
import { DatabaseSync } from 'node:sqlite';
import express from 'express';
import { deviceRoutes } from '../src/modules/devices/routes.js';

async function fixture(t) {
  const database = new DatabaseSync(':memory:');
  database.exec(`
    CREATE TABLE fcm_devices (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      user_id INTEGER NOT NULL,
      registration_id TEXT NOT NULL UNIQUE,
      platform TEXT NOT NULL,
      created_at TEXT,
      updated_at TEXT,
      last_seen_at TEXT
    );
  `);
  const connection = {
    async execute(statement, params = []) {
      const query = database.prepare(statement
        .replaceAll('UTC_TIMESTAMP(3)', 'CURRENT_TIMESTAMP')
        .replace(/ON DUPLICATE KEY UPDATE[\s\S]*$/, 'ON CONFLICT(registration_id) DO UPDATE SET user_id=excluded.user_id,platform=excluded.platform,updated_at=CURRENT_TIMESTAMP,last_seen_at=CURRENT_TIMESTAMP'));
      if (/^\s*SELECT\b/i.test(statement)) return [query.all(...params)];
      const result = query.run(...params);
      return [{ affectedRows: Number(result.changes), insertId: Number(result.lastInsertRowid) }];
    },
  };
  const app = express();
  app.use(express.json());
  app.use((req, res, next) => {
    req.user = { id: Number(req.get('X-Test-User') || 1) };
    next();
  });
  app.use('/devices', deviceRoutes({ execute: connection.execute }));
  app.use((error, req, res, next) => {
    res.status(error.status || 500).json({ error: { code: error.code, message: error.message } });
  });
  const server = app.listen(0, '127.0.0.1');
  await once(server, 'listening');
  t.after(async () => {
    server.closeAllConnections();
    await new Promise(resolve => server.close(resolve));
    database.close();
  });
  const request = async (path, { method = 'GET', user = 1, body } = {}) => {
    const response = await fetch(`http://127.0.0.1:${server.address().port}/devices${path}`, {
      method,
      headers: { 'Content-Type': 'application/json', 'X-Test-User': String(user) },
      body: body === undefined ? undefined : JSON.stringify(body),
    });
    return { status: response.status, data: response.body === null ? null : await response.text() };
  };
  return { database, request };
}

test('FCM registration is stored once and moves when another account uses the device', async t => {
  const { database, request } = await fixture(t);
  const registrationId = 'ABcdEF12-3456_7890';

  assert.equal((await request('/fcm-token', { method: 'PUT', body: { registrationId } })).status, 204);
  assert.equal((await request('/fcm-token', { method: 'PUT', user: 2, body: { registrationId } })).status, 204);
  assert.equal(database.prepare('SELECT COUNT(*) AS count FROM fcm_devices').get().count, 1);
  assert.equal(database.prepare('SELECT user_id FROM fcm_devices WHERE registration_id=?').get(registrationId).user_id, 2);
});

test('FCM registration is removed only by the account that owns it', async t => {
  const { database, request } = await fixture(t);
  const registrationId = 'ABcdEF12-3456_7890';
  await request('/fcm-token', { method: 'PUT', body: { registrationId } });

  assert.equal((await request('/fcm-token', { method: 'DELETE', user: 2, body: { registrationId } })).status, 204);
  assert.equal(database.prepare('SELECT COUNT(*) AS count FROM fcm_devices').get().count, 1);
  assert.equal((await request('/fcm-token', { method: 'DELETE', body: { registrationId } })).status, 204);
  assert.equal(database.prepare('SELECT COUNT(*) AS count FROM fcm_devices').get().count, 0);
});

test('invalid FCM registration IDs are rejected', async t => {
  const { request } = await fixture(t);
  assert.equal((await request('/fcm-token', { method: 'PUT', body: { registrationId: 'short' } })).status, 422);
  assert.equal((await request('/fcm-token', { method: 'PUT', body: { registrationId: 'contains spaces 123456789' } })).status, 422);
});
