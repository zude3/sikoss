import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { DatabaseSync } from 'node:sqlite';
import { FCM_MAX_ATTEMPTS, processFcmOutbox } from '../src/modules/fcm/worker.js';
import { notify } from '../src/modules/notifications/routes.js';
import { addDays, today } from '../src/modules/booking/calendar.js';
import { refreshBilling } from '../src/modules/billing/routes.js';

const retryMigration = readFileSync(new URL('../migrations/071_fcm_retry_devices.sql', import.meta.url), 'utf8');

function fixture() {
  const database = new DatabaseSync(':memory:');
  database.exec(`
    CREATE TABLE notifications (
      id INTEGER PRIMARY KEY, user_id INTEGER, module TEXT, entity_id INTEGER,
      title TEXT, message TEXT, event_key TEXT, created_at TEXT,
      UNIQUE(user_id,event_key)
    );
    CREATE TABLE booking (
      id INTEGER PRIMARY KEY, user_id INTEGER, status TEXT, kamar_id INTEGER,
      tgl_mulai TEXT, tgl_selesai TEXT, durasi_bulan INTEGER
    );
    CREATE TABLE kamar (id INTEGER PRIMARY KEY, harga INTEGER);
    CREATE TABLE booking_modul2 (booking_id INTEGER PRIMARY KEY, monthly_price INTEGER);
    CREATE TABLE tagihan (
      id INTEGER PRIMARY KEY, booking_id INTEGER, status TEXT DEFAULT 'belum_bayar', jatuh_tempo TEXT,
      periode TEXT, periode_selesai TEXT, jumlah INTEGER,
      denda INTEGER DEFAULT 0, hari_terlambat INTEGER DEFAULT 0,
      UNIQUE(booking_id,periode)
    );
    CREATE TABLE kode_pembayaran (status TEXT, kedaluwarsa_at TEXT);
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
  database.prepare(`INSERT INTO notifications VALUES (10,1,'complaints',7,'Komplain diproses','Pembaruan','complaint:22',CURRENT_TIMESTAMP)`).run();
  database.prepare(`INSERT INTO fcm_outbox VALUES (3,10,'pending',0,CURRENT_TIMESTAMP,NULL,NULL,CURRENT_TIMESTAMP,NULL)`).run();
  database.exec(retryMigration);
  const connection = {
    async query(statement) {
      if (/SET TRANSACTION/.test(statement)) return;
    },
    async beginTransaction() { database.exec('BEGIN'); },
    async commit() { database.exec('COMMIT'); },
    async rollback() { database.exec('ROLLBACK'); },
    release() {},
    async execute(statement, params = []) {
      const conflictTarget = statement.startsWith('INSERT INTO tagihan') ? 'booking_id,periode' : 'user_id,event_key';
      const query = database.prepare(statement
        .replace(/UTC_TIMESTAMP\(3\)-INTERVAL 10 MINUTE/g, "datetime('now','-10 minutes')")
        .replace(/TIMESTAMPADD\(SECOND,\?,UTC_TIMESTAMP\(3\)\)/g, "datetime('now', '+' || ? || ' seconds')")
        .replace(/\bUTC_TIMESTAMP\(3\)/g, 'CURRENT_TIMESTAMP')
        .replace(/FOR UPDATE/g, '')
        .replace('ON DUPLICATE KEY UPDATE id=id', `ON CONFLICT(${conflictTarget}) DO NOTHING`)
        .replace('ON DUPLICATE KEY UPDATE notification_id=notification_id', 'ON CONFLICT(notification_id) DO NOTHING')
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

const billingConfig = { fcmEnabled: true, timeZone: 'Asia/Jakarta' };

function billingFixture(eventKey, status, dueOffset) {
  const { database, pool } = fixture();
  database.prepare("UPDATE notifications SET module='billing',entity_id=17,title='Pesan lama',message='Rp1.414.000',event_key=? WHERE id=10").run(eventKey);
  database.prepare("INSERT INTO booking (id,user_id,status) VALUES (9,1,'disetujui')").run();
  database.prepare("INSERT INTO tagihan (id,booking_id,status,jatuh_tempo) VALUES (17,9,?,?)").run(status, addDays(today(billingConfig.timeZone), dueOffset));
  database.prepare("INSERT INTO fcm_devices VALUES (1,1,'valid-token','android',NULL),(2,2,'other-token','android',NULL)").run();
  return { database, pool };
}

test('billing creates the next monthly bill and queues its reminder on H-3', async () => {
  const { database, pool } = fixture();
  const firstDue = '2027-01-15';
  const dueOn = '2027-02-15';
  const reminderDate = '2027-02-12';
  database.prepare('INSERT INTO kamar VALUES (2,1400000)').run();
  database.prepare("INSERT INTO booking VALUES (9,1,'disetujui',2,?,?,2)")
    .run(firstDue, '2027-03-15');
  database.prepare(`INSERT INTO tagihan (booking_id,periode,jatuh_tempo,status)
    VALUES (9,?,?,'lunas')`).run(firstDue, firstDue);
  const cfg = { ...billingConfig, billingSimulationUsers: [] };

  await refreshBilling(pool, cfg, addDays(reminderDate, -1));
  assert.equal(database.prepare('SELECT COUNT(*) AS count FROM tagihan').get().count, 1);

  await refreshBilling(pool, cfg, reminderDate);
  await refreshBilling(pool, cfg, reminderDate);
  const bill = database.prepare('SELECT id,jatuh_tempo FROM tagihan WHERE periode=?').get(dueOn);
  assert.equal(bill?.jatuh_tempo, dueOn);
  const reminders = database.prepare(`SELECT n.user_id,n.entity_id,n.event_key
    FROM notifications n JOIN fcm_outbox o ON o.notification_id=n.id
    WHERE n.module='billing'`).all();
  assert.equal(reminders.length, 1);
  assert.equal(reminders[0].user_id, 1);
  assert.equal(reminders[0].entity_id, bill.id);
  assert.equal(reminders[0].event_key, 'bill-due:' + bill.id);
});

for (const [eventKey, status, dueOffset, title, message] of [
  ['bill-due:17', 'belum_bayar', 3, 'Tagihan sewa segera jatuh tempo',
    'Tagihan sewa Anda jatuh tempo dalam 3 hari. Ketuk untuk melihat detail.'],
  ['bill-overdue:17', 'terlambat', -1, 'Tagihan sewa melewati jatuh tempo',
    'Tagihan sewa Anda belum dibayar. Ketuk untuk melihat detail.'],
]) {
  test('billing push routes to the unpaid bill for ' + eventKey, async () => {
    const { database, pool } = billingFixture(eventKey, status, dueOffset);
    const sender = {
      async sendEachForMulticast(payload) {
        assert.deepEqual(payload.tokens, ['valid-token']);
        assert.deepEqual(payload.data, {
          module: 'billing', billId: '17', notificationId: '10', eventKey,
        });
        assert.deepEqual(payload.notification, { title, body: message });
        return { failureCount: 0, responses: [{ success: true }] };
      },
    };
    assert.equal(await processFcmOutbox(pool, billingConfig, sender), 1);
    assert.equal(database.prepare('SELECT status FROM fcm_outbox WHERE id=3').get().status, 'sent');
  });
}

for (const [reason, eventKey, status, dueOffset] of [
  ['tagihan lunas', 'bill-due:17', 'lunas', 3],
  ['bukti sedang diperiksa', 'bill-overdue:17', 'menunggu_verifikasi', -1],
  ['jatuh tempo berubah', 'bill-due:17', 'belum_bayar', 6],
  ['jadwal lewat', 'bill-overdue:17', 'terlambat', -2],
  ['notifikasi kuitansi lama', 'proof:17:1', 'lunas', -1],
]) {
  test('FCM melewati pengingat yang tidak berlaku karena ' + reason, async () => {
    const { database, pool } = billingFixture(eventKey, status, dueOffset);
    let sends = 0;
    await processFcmOutbox(pool, billingConfig, {
      async sendEachForMulticast() { sends++; },
    });
    assert.equal(sends, 0);
    assert.equal(database.prepare('SELECT last_error_code FROM fcm_outbox WHERE id=3').get().last_error_code, 'billing/reminder-skipped');
  });
}

test('billing keeps proof and receipt in the inbox and queues one reminder', async () => {
  const { database, pool } = fixture();
  await notify(pool, 1, 'billing', 17, 'Bukti pembayaran dikirim', 'Sedang diverifikasi.');
  await notify(pool, 1, 'billing', 17, 'Pembayaran lunas', 'Kuitansi tersedia.', 'proof:17:1');
  for (let attempt = 0; attempt < 2; attempt++) {
    await notify(pool, 1, 'billing', 17, 'Tagihan segera jatuh tempo', 'Lihat detail.', 'bill-due:17', { push: true });
  }
  const rows = database.prepare(`SELECT n.event_key,o.id AS outbox_id FROM notifications n
    LEFT JOIN fcm_outbox o ON n.id=o.notification_id WHERE n.module='billing' ORDER BY n.id`).all();
  assert.equal(rows.length, 3);
  assert.equal(rows[0].outbox_id, null);
  assert.equal(rows[1].outbox_id, null);
  assert.equal(rows[2].event_key, 'bill-due:17');
  assert.ok(rows[2].outbox_id);
});

test('favorite availability repeats are deduplicated by their event key', async () => {
  const { database, pool } = fixture();
  const eventKey = 'favorite-available:12:2026-12-14';
  await notify(pool, 1, 'catalog', 12, 'Kamar favorit tersedia', 'Kos Dahlia kembali memiliki kamar tersedia.', eventKey);
  await notify(pool, 1, 'catalog', 12, 'Kamar favorit tersedia', 'Kos Dahlia kembali memiliki kamar tersedia.', eventKey);
  const rows = database.prepare(`SELECT id,event_key FROM notifications
    WHERE user_id=1 AND module='catalog' AND entity_id=12`).all();
  assert.equal(rows.length, 1);
  assert.equal(rows[0].event_key, eventKey);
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

test('a successful device is not retried when the other token is expired', async t => {
  const { database, pool } = fixture();
  t.after(() => database.close());
  database.exec(`INSERT INTO fcm_devices VALUES
    (1,1,'valid-token','android',NULL),(2,1,'expired-token','android',NULL)`);
  let sends = 0;
  const sender = { async sendEachForMulticast() {
    sends++;
    return { failureCount: 1, responses: [
      { success: true },
      { success: false, error: { code: 'messaging/registration-token-not-registered' } },
    ] };
  } };
  await processFcmOutbox(pool, { fcmEnabled: true }, sender);
  await processFcmOutbox(pool, { fcmEnabled: true }, sender);
  assert.equal(sends, 1);
  assert.equal(database.prepare('SELECT status FROM fcm_outbox WHERE id=3').get().status, 'sent');
  assert.equal(database.prepare('SELECT COUNT(*) AS total FROM fcm_devices').get().total, 1);
});

function bookingRetryFixture(t) {
  const { database, pool } = fixture();
  t.after(() => database.close());
  database.prepare("UPDATE notifications SET module='booking' WHERE id=10").run();
  database.exec(`
    INSERT INTO fcm_devices VALUES
      (1,1,'received-token','android',NULL),
      (2,1,'retry-token','android',NULL);
  `);
  const readJob = database.prepare('SELECT status,attempts,retry_device_ids FROM fcm_outbox WHERE id=3');
  const makeDue = database.prepare('UPDATE fcm_outbox SET next_attempt_at=CURRENT_TIMESTAMP WHERE id=3');
  return { database, pool, readJob, makeDue };
}

function retryableFailure() {
  return { success: false, error: { code: 'messaging/server-unavailable' } };
}

test('an existing booking outbox retries only the device that failed temporarily', async t => {
  const { database, pool, readJob, makeDue } = bookingRetryFixture(t);
  database.prepare("INSERT INTO fcm_devices VALUES (3,1,'invalid-token','android',NULL)").run();
  const deliveries = [];
  const sender = {
    async sendEachForMulticast({ tokens }) {
      deliveries.push(tokens);
      if (deliveries.length > 1) {
        return { failureCount: 0, responses: tokens.map(() => ({ success: true })) };
      }
      const responses = tokens.map(token => {
        if (token === 'invalid-token') {
          return { success: false, error: { code: 'messaging/registration-token-not-registered' } };
        }
        return token === 'retry-token' ? retryableFailure() : { success: true };
      });
      return { failureCount: 2, responses };
    },
  };

  assert.equal(readJob.get().retry_device_ids, null);
  assert.equal(await processFcmOutbox(pool, { fcmEnabled: true }, sender), 1);
  assert.deepEqual([...deliveries[0]].sort(), ['invalid-token', 'received-token', 'retry-token']);
  assert.equal(readJob.get().status, 'pending');
  assert.deepEqual(JSON.parse(readJob.get().retry_device_ids), [2]);
  assert.equal(database.prepare('SELECT id FROM fcm_devices WHERE id=3').get(), undefined);

  assert.equal(await processFcmOutbox(pool, { fcmEnabled: true }, sender), 0);
  makeDue.run();
  assert.equal(await processFcmOutbox(pool, { fcmEnabled: true }, sender), 1);
  assert.deepEqual(deliveries[1], ['retry-token']);
  const sent = readJob.get();
  assert.equal(sent.status, 'sent');
  assert.equal(sent.attempts, 2);
  assert.equal(sent.retry_device_ids, null);
});

test('a total provider failure during retry keeps the previously narrowed recipient list', async t => {
  const { pool, readJob, makeDue } = bookingRetryFixture(t);
  const deliveries = [];
  const sender = {
    async sendEachForMulticast({ tokens }) {
      deliveries.push(tokens);
      if (deliveries.length === 1) {
        return {
          failureCount: 1,
          responses: tokens.map(token => token === 'retry-token' ? retryableFailure() : { success: true }),
        };
      }
      if (deliveries.length === 2) throw new Error('Firebase tidak dapat dijangkau');
      return { failureCount: 0, responses: tokens.map(() => ({ success: true })) };
    },
  };

  await processFcmOutbox(pool, { fcmEnabled: true }, sender);
  makeDue.run();
  await processFcmOutbox(pool, { fcmEnabled: true }, sender);
  assert.equal(readJob.get().status, 'pending');
  assert.deepEqual(JSON.parse(readJob.get().retry_device_ids), [2]);
  makeDue.run();
  await processFcmOutbox(pool, { fcmEnabled: true }, sender);
  assert.deepEqual(deliveries.slice(1), [['retry-token'], ['retry-token']]);
  assert.equal(readJob.get().status, 'sent');
});

test('a retry skips a device that moved to another tenant and a newly registered device', async t => {
  const { database, pool, readJob, makeDue } = bookingRetryFixture(t);
  const deliveries = [];
  const sender = {
    async sendEachForMulticast({ tokens }) {
      deliveries.push(tokens);
      return {
        failureCount: 1,
        responses: tokens.map(token => token === 'retry-token' ? retryableFailure() : { success: true }),
      };
    },
  };

  await processFcmOutbox(pool, { fcmEnabled: true }, sender);
  assert.deepEqual(JSON.parse(readJob.get().retry_device_ids), [2]);
  database.prepare('UPDATE fcm_devices SET user_id=2 WHERE id=2').run();
  database.prepare("INSERT INTO fcm_devices VALUES (3,1,'new-token','android',NULL)").run();
  makeDue.run();
  assert.equal(await processFcmOutbox(pool, { fcmEnabled: true }, sender), 1);
  assert.equal(deliveries.length, 1);
  assert.equal(readJob.get().status, 'sent');
  assert.equal(readJob.get().retry_device_ids, null);
});

test('an invalid-token response does not delete a registration that moved during delivery', async t => {
  const { database, pool, readJob } = bookingRetryFixture(t);
  const sender = {
    async sendEachForMulticast({ tokens }) {
      database.prepare('UPDATE fcm_devices SET user_id=2 WHERE id=2').run();
      return {
        failureCount: 1,
        responses: tokens.map(token => token === 'retry-token'
          ? { success: false, error: { code: 'messaging/invalid-registration-token' } }
          : { success: true }),
      };
    },
  };

  assert.equal(await processFcmOutbox(pool, { fcmEnabled: true }, sender), 1);
  assert.equal(database.prepare('SELECT user_id FROM fcm_devices WHERE id=2').get().user_id, 2);
  assert.equal(readJob.get().status, 'sent');
});

test('a partial billing push is skipped on retry when the bill is paid meanwhile', async t => {
  const { database, pool } = billingFixture('bill-due:17', 'belum_bayar', 3);
  t.after(() => database.close());
  database.prepare("INSERT INTO fcm_devices VALUES (3,1,'billing-retry','android',NULL)").run();
  let deliveries = 0;
  const sender = {
    async sendEachForMulticast({ tokens }) {
      deliveries++;
      return {
        failureCount: 1,
        responses: tokens.map(token => token === 'billing-retry' ? retryableFailure() : { success: true }),
      };
    },
  };

  await processFcmOutbox(pool, billingConfig, sender);
  database.prepare("UPDATE tagihan SET status='lunas' WHERE id=17").run();
  database.prepare('UPDATE fcm_outbox SET next_attempt_at=CURRENT_TIMESTAMP WHERE id=3').run();
  assert.equal(await processFcmOutbox(pool, billingConfig, sender), 1);
  assert.equal(deliveries, 1);
  const job = database.prepare('SELECT status,last_error_code,retry_device_ids FROM fcm_outbox WHERE id=3').get();
  assert.equal(job.status, 'failed');
  assert.equal(job.last_error_code, 'billing/reminder-skipped');
  assert.equal(job.retry_device_ids, null);
});
