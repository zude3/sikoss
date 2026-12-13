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

function devicesForAttempt(devices, retryDeviceIds) {
  if (retryDeviceIds === null) return devices;
  const ids = typeof retryDeviceIds === 'string' ? JSON.parse(retryDeviceIds) : retryDeviceIds;
  const retrySet = new Set(ids);
  return devices.filter(device => retrySet.has(device.id));
}

function markOutboxSent(db, jobId) {
  return sql(db, `UPDATE fcm_outbox SET status='sent',sent_at=UTC_TIMESTAMP(3),
    processing_started_at=NULL,last_error_code=NULL,retry_device_ids=NULL WHERE id=?`, [jobId]);
}

export async function processFcmOutbox(db, cfg, sender = null) {
  if (!cfg.fcmEnabled) return 0;

  await sql(db, `UPDATE fcm_outbox SET status='pending',processing_started_at=NULL
    WHERE status='processing' AND processing_started_at<UTC_TIMESTAMP(3)-INTERVAL 10 MINUTE`);

  const jobs = await sql(db, `SELECT o.id,o.notification_id,n.user_id,n.module,
      n.entity_id,n.title,n.message,n.event_key
    FROM fcm_outbox o JOIN notifications n ON n.id=o.notification_id
    WHERE o.status='pending' AND o.next_attempt_at<=UTC_TIMESTAMP(3)
    ORDER BY o.next_attempt_at,o.id LIMIT 50`);

  if (!jobs.length) return 0;
  let processed = 0;

  for (const job of jobs) {
    const claimed = await transaction(db, async conn => {
      const row = await one(conn, `SELECT id,attempts,retry_device_ids FROM fcm_outbox
        WHERE id=? AND status='pending' AND next_attempt_at<=UTC_TIMESTAMP(3) FOR UPDATE`,
        [job.id]);
      if (!row) return null;
      await sql(conn, `UPDATE fcm_outbox SET status='processing',attempts=attempts+1,
        processing_started_at=UTC_TIMESTAMP(3) WHERE id=?`,
        [job.id]);
      return row;
    });
    if (!claimed) continue;

    processed++;
    if (job.module === 'reviews') {
      const eligible = await one(db, `SELECT b.id FROM booking b
        WHERE b.id=? AND b.user_id=? AND b.status IN ('disetujui','selesai') AND COALESCE(b.checkout_on,b.tgl_selesai)<=?
        AND NOT EXISTS (SELECT 1 FROM ulasan v WHERE v.booking_id=b.id)`,
        [job.entity_id, job.user_id, today(cfg.timeZone ?? 'Asia/Jakarta')]);
      if (!eligible) {
        await sql(db, `UPDATE fcm_outbox SET status='failed',processing_started_at=NULL,
          last_error_code='reviews/not-eligible',retry_device_ids=NULL WHERE id=?`, [job.id]);
        continue;
      }
    }
    const registered = await sql(db, `SELECT id,registration_id FROM fcm_devices
      WHERE user_id=? AND platform='android'`, [job.user_id]);
    const devices = devicesForAttempt(registered, claimed.retry_device_ids);

    if (!devices.length) {
      if (job.module === 'reviews' && claimed.retry_device_ids === null) {
        // A reminder created before the tenant logs in must wait for device registration.
        await waitForReviewDevice(db, job.id);
        continue;
      }
      await markOutboxSent(db, job.id);
      continue;
    }

    const tokens = devices.map(device => device.registration_id);
    const billing = job.module === 'billing';
    const booking = job.module === 'booking';
    const attempts = claimed.attempts + 1;
    let retryIds = devices.map(device => device.id);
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
            processing_started_at=NULL,retry_device_ids=NULL WHERE id=?`, [job.id]);
          continue;
        }
      }
      const messaging = sender ?? getFcmMessaging();
      const response = await messaging.sendEachForMulticast({
        tokens,
        notification: {
          title: reminder?.title ?? job.title,
          body: reminder?.message ?? (['reviews', 'catalog'].includes(job.module)
            ? job.message
            : booking
              ? 'Lihat hasil pengajuan di SiKos.'
              : 'Ada pembaruan pada komplain Anda.'),
        },
        data: {
          module: String(job.module),
          [billing
            ? 'billId'
            : booking || job.module === 'reviews'
              ? 'bookingId'
              : job.module === 'catalog'
                ? 'propertyId'
                : 'complaintId']: String(job.entity_id),
          notificationId: String(job.notification_id),
          eventKey: job.event_key ?? '',
        },
        android: {
          priority: 'high',
          notification: { channelId: 'sikos_updates', tag: 'sikos-' + job.notification_id },
        },
      });

      // Firebase returns the result for each token in the same order.
      retryIds = devices.flatMap((device, index) => {
        const result = response.responses[index];
        return result?.success || isInvalidTokenError(result?.error?.code) ? [] : [device.id];
      });
      for (const [index, device] of devices.entries()) {
        const result = response.responses[index];
        const registration = [device.id, job.user_id, device.registration_id];
        if (result?.success) {
          await sql(db, `UPDATE fcm_devices SET last_seen_at=UTC_TIMESTAMP(3)
            WHERE id=? AND user_id=? AND registration_id=?`, registration);
        } else if (isInvalidTokenError(result?.error?.code)) {
          await sql(db, 'DELETE FROM fcm_devices WHERE id=? AND user_id=? AND registration_id=?', registration);
        }
      }

      if (retryIds.length) {
        await retryOutboxJob(db, job.id, attempts, 'messaging/send-failed', retryIds);
      } else if (job.module === 'reviews' && claimed.retry_device_ids === null &&
        response.responses.every(result => isInvalidTokenError(result?.error?.code))) {
        await waitForReviewDevice(db, job.id);
      } else {
        await markOutboxSent(db, job.id);
      }
    } catch (error) {
      if (retryIds.length) {
        await retryOutboxJob(db, job.id, attempts, errorCode(error), retryIds);
      } else {
        await markOutboxSent(db, job.id);
      }
    }
  }

  return processed;
}

async function retryOutboxJob(db, jobId, attempts, errorCode, retryIds) {
  if (attempts >= FCM_MAX_ATTEMPTS) {
    await sql(db, `UPDATE fcm_outbox SET status='failed',attempts=?,
      last_error_code=?,processing_started_at=NULL,retry_device_ids=NULL WHERE id=?`,
      [attempts, errorCode, jobId]);
    return;
  }
  await sql(db, `UPDATE fcm_outbox SET status='pending',attempts=?,
    next_attempt_at=TIMESTAMPADD(SECOND,?,UTC_TIMESTAMP(3)),
    last_error_code=?,processing_started_at=NULL,retry_device_ids=? WHERE id=?`,
    [attempts, retryDelay(attempts), errorCode, JSON.stringify(retryIds), jobId]);
}
