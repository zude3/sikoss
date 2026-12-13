import test from 'node:test';
import assert from 'node:assert/strict';
import { DatabaseSync } from 'node:sqlite';
import { FCM_MAX_ATTEMPTS, processFcmOutbox } from '../src/modules/fcm/worker.js';

function fixture() {
  const database = new DatabaseSync(':memory:');
  database.exec(`
    CREATE TABLE notifications (
      id INTEGER PRIMARY KEY, user_id INTEGER, module TEXT, entity_id INTEGER,
      title TEXT, message TEXT, event_key TEXT
    );
    CREATE TABLE fcm_devices (
      id INTEGER PRIMARY KEY, user_id INTEGER, registration_id TEXT,
      platform TEXT, last_seen_at TEXT
    );
    CREATE TABLE fcm_outbox (
      id INTEGER PRIMARY KEY, notification_id INTEGER UNIQUE, status TEXT,
      attempts INTEGER, next_attempt_at TEXT, last_error_code TEXT,
      processing_started_at TEXT, created_at TEXT, sent_at TEXT
    );
  `);
  database.prepare(`INSERT INTO notifications VALUES (10,1,'complaints',7,'Komplain diproses','Pembaruan','complaint:22')`).run();
  database.prepare(`INSERT INTO fcm_outbox VALUES (3,10,'pending',0,CURRENT_TIMESTAMP,NULL,NULL,CURRENT_TIMESTAMP,NULL)`).run();
  const connection = {
    async query(statement) {
      if (/SET TRANSACTION/.test(statement)) return;
    },
    async beginTransaction() { database.exec('BEGIN'); },
    async commit() { database.exec('COMMIT'); },
    async rollback() { database.exec('ROLLBACK'); },
    release() {},
    async execute(statement, params = []) {
      const query = database.prepare(statement
        .replace(/UTC_TIMESTAMP\(3\)-INTERVAL 10 MINUTE/g, "datetime('now','-10 minutes')")
        .replace(/TIMESTAMPADD\(SECOND,\?,UTC_TIMESTAMP\(3\)\)/g, "datetime('now', '+' || ? || ' seconds')")
        .replace(/\bUTC_TIMESTAMP\(3\)/g, 'CURRENT_TIMESTAMP')
        .replace(/FOR UPDATE/g, '')
      );
      if (/^\s*SELECT\b/i.test(statement)) return [query.all(...params)];
      const result = query.run(...params);
      return [{ affectedRows: Number(result.changes), insertId: Number(result.lastInsertRowid) }];
    },
  };
  const pool = {
    execute: connection.execute,
    async getConnection() { return connection; },
  };
  return { database, pool };
}

test('FCM outbox sends one privacy-safe complaint push and marks it sent', async () => {
  const { database, pool } = fixture();
  database.prepare(`INSERT INTO fcm_devices VALUES (1,1,'valid-fcm-token','android',NULL)`).run();
  let payload;
  const sender = {
    async sendEachForMulticast(message) {
      payload = message;
      return { failureCount: 0, responses: [{ success: true }] };
    },
  };

  assert.equal(await processFcmOutbox(pool, { fcmEnabled: true }, sender), 1);
  assert.equal(database.prepare(`SELECT status FROM fcm_outbox WHERE id=3`).get().status, 'sent');
  assert.equal(payload.notification.body, 'Ada pembaruan pada komplain Anda.');
  assert.equal(payload.data.complaintId, '7');
  assert.equal(payload.data.notificationId, '10');
  assert.equal(payload.android.notification.channelId, 'sikos_updates');
  assert.equal(payload.notification.title, 'Komplain diproses');
  assert.equal(database.prepare(`SELECT last_seen_at FROM fcm_devices WHERE id=1`).get().last_seen_at === null, false);
});

test('booking decisions send the booking ID only to the tenant’s Android devices', async () => {
  const { database, pool } = fixture();
  database.prepare(`UPDATE notifications SET module='booking', entity_id=42,
    title='Perpanjangan sewa disetujui', event_key='booking:42:approved' WHERE id=10`).run();
  database.exec(`
    INSERT INTO fcm_devices VALUES
      (1,1,'tenant-android','android',NULL),
      (2,2,'other-tenant','android',NULL),
      (3,1,'tenant-ios','ios',NULL);
  `);
  const sender = {
    async sendEachForMulticast(message) {
      assert.deepEqual(message.tokens, ['tenant-android']);
      assert.deepEqual(message.data, {
        module: 'booking',
        bookingId: '42',
        notificationId: '10',
        eventKey: 'booking:42:approved',
      });
      assert.deepEqual(message.notification, {
        title: 'Perpanjangan sewa disetujui',
        body: 'Lihat hasil pengajuan di SiKos.',
      });
      return { failureCount: 0, responses: [{ success: true }] };
    },
  };

  assert.equal(await processFcmOutbox(pool, { fcmEnabled: true }, sender), 1);
  assert.equal(database.prepare('SELECT status FROM fcm_outbox WHERE id=3').get().status, 'sent');
  assert.equal(await processFcmOutbox(pool, { fcmEnabled: true }, sender), 0);
});

test('invalid FCM registration tokens are removed and do not retry', async () => {
  const { database, pool } = fixture();
  database.prepare(`INSERT INTO fcm_devices VALUES (1,1,'invalid-fcm-token','android',NULL)`).run();
  const sender = {
    async sendEachForMulticast() {
      return {
        failureCount: 1,
        responses: [{
          success: false,
          error: { code: 'messaging/registration-token-not-registered' },
        }],
      };
    },
  };

  assert.equal(await processFcmOutbox(pool, { fcmEnabled: true }, sender), 1);
  assert.equal(database.prepare(`SELECT COUNT(*) AS count FROM fcm_devices`).get().count, 0);
  assert.equal(database.prepare(`SELECT status FROM fcm_outbox WHERE id=3`).get().status, 'sent');
});

test('temporary FCM failures are retried with an increasing attempt count', async () => {
  const { database, pool } = fixture();
  database.prepare(`INSERT INTO fcm_devices VALUES (1,1,'temporary-fcm-token','android',NULL)`).run();
  const sender = {
    async sendEachForMulticast() {
      return {
        failureCount: 1,
        responses: [{
          success: false,
          error: { code: 'messaging/server-unavailable' },
        }],
      };
    },
  };

  assert.equal(await processFcmOutbox(pool, { fcmEnabled: true }, sender), 1);
  const job = database.prepare(`SELECT status,attempts,last_error_code FROM fcm_outbox WHERE id=3`).get();
  assert.equal(job.status, 'pending');
  assert.equal(job.attempts, 1);
  assert.equal(job.last_error_code, 'messaging/send-failed');
});

test('a booking push stops retrying after the final attempt without deleting the device', async t => {
  const { database, pool } = fixture();
  t.after(() => database.close());
  database.prepare("UPDATE notifications SET module='booking' WHERE id=10").run();
  database.prepare('UPDATE fcm_outbox SET attempts=? WHERE id=3').run(FCM_MAX_ATTEMPTS - 1);
  database.prepare("INSERT INTO fcm_devices VALUES (1,1,'tenant-android','android',NULL)").run();
  let deliveries = 0;
  const sender = {
    async sendEachForMulticast() {
      deliveries++;
      throw Object.assign(new Error('FCM service unavailable'), {
        code: 'messaging/server-unavailable',
      });
    },
  };

  assert.equal(await processFcmOutbox(pool, { fcmEnabled: true }, sender), 1);
  const job = database.prepare(`SELECT status,attempts,last_error_code,processing_started_at
    FROM fcm_outbox WHERE id=3`).get();
  assert.equal(job.status, 'failed');
  assert.equal(job.attempts, FCM_MAX_ATTEMPTS);
  assert.match(job.last_error_code, /^messaging\/server-unavailable/);
  assert.equal(job.processing_started_at, null);
  assert.equal(database.prepare('SELECT COUNT(*) AS total FROM fcm_devices').get().total, 1);
  assert.equal(await processFcmOutbox(pool, { fcmEnabled: true }, sender), 0);
  assert.equal(deliveries, 1);
});

test('a booking push with no matching Android registration never targets another tenant', async t => {
  const { database, pool } = fixture();
  t.after(() => database.close());
  database.prepare("UPDATE notifications SET module='booking' WHERE id=10").run();
  database.exec(`
    INSERT INTO fcm_devices VALUES
      (1,2,'other-tenant-android','android',NULL),
      (2,1,'tenant-ios','ios',NULL);
  `);
  let deliveries = 0;
  const sender = { async sendEachForMulticast() { deliveries++; } };

  assert.equal(await processFcmOutbox(pool, { fcmEnabled: true }, sender), 1);
  assert.equal(deliveries, 0);
  const job = database.prepare('SELECT status,last_error_code FROM fcm_outbox WHERE id=3').get();
  assert.equal(job.status, 'sent');
  assert.equal(job.last_error_code, null);
  assert.equal(await processFcmOutbox(pool, { fcmEnabled: true }, sender), 0);
});

test('FCM worker is disabled without Firebase sending', async () => {
  const { pool } = fixture();
  let invoked = false;
  const sender = {
    async sendEachForMulticast() {
      invoked = true;
    },
  };

  assert.equal(await processFcmOutbox(pool, { fcmEnabled: false }, sender), 0);
  assert.equal(invoked, false);
});
