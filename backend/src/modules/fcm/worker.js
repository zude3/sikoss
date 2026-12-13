import { getFcmMessaging } from './firebase.js';
import { one, sql, transaction } from '../../db/index.js';
import { billingReminderFor } from '../billing/reminders.js';
import { addDays, today } from '../booking/calendar.js';

export const FCM_MAX_ATTEMPTS = 5;

function retryDelay(attempts) {
  return Math.min(300, 30 * (2 ** Math.max(0, attempts - 1)));
}

function isInvalidTokenError(code) {
  return [
    'messaging/registration-token-not-registered',
    'messaging/invalid-registration-token',
  ].includes(code);
}

function errorCode(error) {
  const code = String(error?.code ?? error?.name ?? 'messaging/send-failed');
  const message = typeof error?.message === 'string'
    ? `:${error.message}`
    : '';
  return (code + message).slice(0, 80);
}

export async function processFcmOutbox(db, cfg, sender = null) {
  if (!cfg.fcmEnabled) return 0;

  await sql(db, `UPDATE fcm_outbox SET status='pending',processing_started_at=NULL
    WHERE status='processing' AND processing_started_at<UTC_TIMESTAMP(3)-INTERVAL 10 MINUTE`);

  const jobs = await sql(db, `SELECT o.id,o.notification_id,o.attempts,n.user_id,n.module,
      n.entity_id,n.title,n.message,n.event_key
    FROM fcm_outbox o JOIN notifications n ON n.id=o.notification_id
    WHERE o.status='pending' AND o.next_attempt_at<=UTC_TIMESTAMP(3)
    ORDER BY o.next_attempt_at,o.id LIMIT 50`);

  const messaging = sender ?? getFcmMessaging();
  let processed = 0;

  for (const job of jobs) {
    const claimed = await transaction(db, async conn => {
      const row = await one(conn, `SELECT id,attempts FROM fcm_outbox
        WHERE id=? AND status='pending' AND next_attempt_at<=UTC_TIMESTAMP(3) FOR UPDATE`,
        [job.id]);
      if (!row) return false;
      await sql(conn, `UPDATE fcm_outbox SET status='processing',attempts=attempts+1,
        processing_started_at=UTC_TIMESTAMP(3) WHERE id=?`,
        [job.id]);
      return true;
    });
    if (!claimed) continue;

    processed++;
    const devices = await sql(db, `SELECT id,registration_id FROM fcm_devices
      WHERE user_id=? AND platform='android'`, [job.user_id]);

    if (!devices.length) {
      await sql(db, `UPDATE fcm_outbox SET status='sent',sent_at=UTC_TIMESTAMP(3),
        processing_started_at=NULL,last_error_code=NULL WHERE id=?`, [job.id]);
      continue;
    }

    const tokens = devices.map(device => device.registration_id);
    const billing = job.module === 'billing';
    const booking = job.module === 'booking';
    try {
      const reminder = billing ? billingReminderFor(job.event_key, job.entity_id) : null;
      if (billing) {
        // Status atau jatuh tempo bisa berubah setelah pengingat masuk antrean.
        const bill = reminder && await one(db, `SELECT i.id FROM tagihan i JOIN booking b ON b.id=i.booking_id
          WHERE i.id=? AND b.user_id=? AND b.status<>'dibatalkan'
          AND i.status IN ('belum_bayar','terlambat','ditolak') AND i.jatuh_tempo=?`,
          [job.entity_id, job.user_id, addDays(today(cfg.timeZone), reminder.dueOffset)]);
        if (!bill) {
          await sql(db, `UPDATE fcm_outbox SET status='failed',last_error_code='billing/reminder-skipped',
            processing_started_at=NULL WHERE id=?`, [job.id]);
          continue;
        }
      }
      const response = await messaging.sendEachForMulticast({
        tokens,
        notification: {
          title: reminder?.title ?? job.title,
          body: reminder?.message ?? (booking ? 'Lihat hasil pengajuan di SiKos.' : 'Ada pembaruan pada komplain Anda.'),
        },
        data: {
          module: String(job.module),
          [billing ? 'billId' : booking ? 'bookingId' : 'complaintId']: String(job.entity_id),
          notificationId: String(job.notification_id),
          eventKey: job.event_key ?? '',
        },
        android: {
          priority: 'high',
          notification: { channelId: 'sikos_updates' },
        },
      });

      for (let index = 0; index < response.responses.length; index++) {
        const result = response.responses[index];
        if (!result.success) continue;
        await sql(db, 'UPDATE fcm_devices SET last_seen_at=UTC_TIMESTAMP(3) WHERE id=?',
          [devices[index].id]);
      }

      for (let index = 0; index < response.responses.length; index++) {
        const result = response.responses[index];
        const code = result.error?.code ?? null;
        if (code && isInvalidTokenError(code)) {
          await sql(db, 'DELETE FROM fcm_devices WHERE id=?', [devices[index].id]);
        }
      }

      if (response.failureCount === 0) {
        await sql(db, `UPDATE fcm_outbox SET status='sent',sent_at=UTC_TIMESTAMP(3),
          processing_started_at=NULL,last_error_code=NULL WHERE id=?`, [job.id]);
      } else {
        const allInvalid = response.responses.every(result =>
          result.error && isInvalidTokenError(result.error.code));
        if (allInvalid) {
          await sql(db, `UPDATE fcm_outbox SET status='sent',sent_at=UTC_TIMESTAMP(3),
            processing_started_at=NULL,last_error_code=NULL WHERE id=?`, [job.id]);
          continue;
        }
        const retryable = response.responses.some(result =>
          result.error && !isInvalidTokenError(result.error.code));
        await retryOutboxJob(db, job.id, job.attempts + 1,
          retryable ? 'messaging/send-failed' : 'messaging/invalid-token');
      }
    } catch (error) {
      await retryOutboxJob(db, job.id, job.attempts + 1, errorCode(error));
    }
  }

  return processed;
}

async function retryOutboxJob(db, jobId, attempts, errorCode) {
  if (attempts >= FCM_MAX_ATTEMPTS) {
    await sql(db, `UPDATE fcm_outbox SET status='failed',attempts=?,
      last_error_code=?,processing_started_at=NULL WHERE id=?`,
      [attempts, errorCode, jobId]);
    return;
  }
  await sql(db, `UPDATE fcm_outbox SET status='pending',attempts=?,
    next_attempt_at=TIMESTAMPADD(SECOND,?,UTC_TIMESTAMP(3)),
    last_error_code=?,processing_started_at=NULL WHERE id=?`,
    [attempts, retryDelay(attempts), errorCode, jobId]);
}
