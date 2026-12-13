import { Router } from 'express';
import { id, missing } from '../../errors.js';
import { one, sql } from '../../db/index.js';
import { billingReminderFor } from '../billing/reminders.js';

export async function notify(db, userId, module, entityId, title, message, key = null) {
  await sql(db, 'INSERT INTO notifications (user_id,module,entity_id,title,message,event_key,created_at) VALUES (?,?,?,?,?,?,UTC_TIMESTAMP(3)) ON DUPLICATE KEY UPDATE id=id',
    [userId, module, entityId, title, message, key]);
  if (module !== 'complaints' && !(module === 'billing' && billingReminderFor(key, entityId))) return;
  const notification = await one(db, `SELECT id FROM notifications
    WHERE user_id=? AND module=? AND entity_id=? AND
      ((? IS NULL AND event_key IS NULL) OR event_key=?)
    ORDER BY id DESC LIMIT 1`,
    [userId, module, entityId, key, key]);
  if (!notification) return;
  await sql(db, `INSERT INTO fcm_outbox
    (notification_id,status,attempts,next_attempt_at,created_at)
    VALUES (?, 'pending', 0, UTC_TIMESTAMP(3), UTC_TIMESTAMP(3))
    ON DUPLICATE KEY UPDATE notification_id=notification_id`,
    [notification.id]);
}

export function notificationRoutes(db) {
  const router = Router();
  router.get('/', async (req, res) => {
    res.json(await sql(db, 'SELECT id,module,entity_id,title,message,read_at,created_at FROM notifications WHERE user_id=? ORDER BY id DESC LIMIT 100', [req.user.id]));
  });
  router.get('/:id', async (req, res) => {
    const row = await one(db, 'SELECT id,module,entity_id,title,message,read_at,created_at FROM notifications WHERE id=? AND user_id=?',
      [id(req.params.id), req.user.id]);
    if (!row) throw missing('Notifikasi tidak ditemukan.');
    res.json(row);
  });
  router.patch('/read', async (req, res) => {
    await sql(db, 'UPDATE notifications SET read_at=UTC_TIMESTAMP(3) WHERE user_id=? AND read_at IS NULL', [req.user.id]);
    res.sendStatus(204);
  });
  router.patch('/:id/read', async (req, res) => {
    await sql(db, 'UPDATE notifications SET read_at=COALESCE(read_at,UTC_TIMESTAMP(3)) WHERE id=? AND user_id=?', [id(req.params.id), req.user.id]);
    res.sendStatus(204);
  });
  return router;
}
