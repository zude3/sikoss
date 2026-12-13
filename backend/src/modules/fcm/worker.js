import { getFcmMessaging } from './firebase.js';
import { one, sql, transaction } from '../../db/index.js';
import { today } from '../booking/calendar.js';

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

async function waitForReviewDevice(db, jobId) {
  await sql(db, `UPDATE fcm_outbox SET status='pending',attempts=attempts-1,
    next_attempt_at=TIMESTAMPADD(SECOND,?,UTC_TIMESTAMP(3)),processing_started_at=NULL,
    last_error_code='reviews/no-device' WHERE id=?`, [60, jobId]);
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

  if (!jobs.length) return 0;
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
    if (job.module === 'reviews') {
      const eligible = await one(db, `SELECT b.id FROM booking b
        WHERE b.id=? AND b.user_id=? AND b.status IN ('disetujui','selesai') AND b.tgl_selesai<=?
        AND NOT EXISTS (SELECT 1 FROM ulasan v WHERE v.booking_id=b.id)`,
        [job.entity_id, job.user_id, today(cfg.timeZone ?? 'Asia/Jakarta')]);
      if (!eligible) {
        await sql(db, `UPDATE fcm_outbox SET status='failed',processing_started_at=NULL,
          last_error_code='reviews/not-eligible' WHERE id=?`, [job.id]);
        continue;
      }
    }
    const devices = await sql(db, `SELECT id,registration_id FROM fcm_devices
      WHERE user_id=? AND platform='android'`, [job.user_id]);

    if (!devices.length) {
      if (job.module === 'reviews') {
        // A reminder created before the tenant logs in must wait for device registration.
        await waitForReviewDevice(db, job.id);
        continue;
      }
      await sql(db, `UPDATE fcm_outbox SET status='sent',sent_at=UTC_TIMESTAMP(3),
        processing_started_at=NULL,last_error_code=NULL WHERE id=?`, [job.id]);
      continue;
    }

    const tokens = devices.map(device => device.registration_id);
    const booking = job.module === 'booking';
    try {
      const messaging = sender ?? getFcmMessaging();
      const response = await messaging.sendEachForMulticast({
        tokens,
        notification: {
          title: job.title,
          body: job.module === 'reviews' ? job.message
            : booking ? 'Lihat hasil pengajuan di SiKos.' : 'Ada pembaruan pada komplain Anda.',
        },
        data: {
          module: String(job.module),
          [booking || job.module === 'reviews' ? 'bookingId' : 'complaintId']: String(job.entity_id),
          notificationId: String(job.notification_id),
          eventKey: job.event_key ?? '',
        },
        android: {
          priority: 'high',
          notification: { channelId: 'sikos_updates', tag: 'sikos-' + job.notification_id },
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
          if (job.module === 'reviews') {
            await waitForReviewDevice(db, job.id);
            continue;
          }
          await sql(db, `UPDATE fcm_outbox SET status='sent',sent_at=UTC_TIMESTAMP(3),
            processing_started_at=NULL,last_error_code=NULL WHERE id=?`, [job.id]);
          continue;
        }
        const retryable = response.responses.some(result =>
          result.error && !isInvalidTokenError(result.error.code));
        if (retryable) {
          await retryOutboxJob(db, job.id, job.attempts + 1, 'messaging/send-failed');
        } else {
          // Successful recipients do not need another push when only expired tokens failed.
          await sql(db, `UPDATE fcm_outbox SET status='sent',sent_at=UTC_TIMESTAMP(3),
            processing_started_at=NULL,last_error_code=NULL WHERE id=?`, [job.id]);
        }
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
