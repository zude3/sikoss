import { Router } from 'express';
import { invalid } from '../../errors.js';
import { sql } from '../../db/index.js';

function registrationId(value) {
  if (typeof value !== 'string') throw invalid('ID registrasi perangkat wajib diisi.');
  const registration = value.trim();
  if (registration.length < 16 || registration.length > 255) {
    throw invalid('ID registrasi perangkat tidak valid.');
  }
  if (!/^[A-Za-z0-9:_-]+$/.test(registration)) {
    throw invalid('ID registrasi perangkat tidak valid.');
  }
  return registration;
}

export function deviceRoutes(db) {
  const router = Router();

  router.put('/fcm-token', async (req, res) => {
    const registration = registrationId(req.body?.registrationId);
    await sql(db, `INSERT INTO fcm_devices
      (user_id,registration_id,platform,created_at,updated_at,last_seen_at)
      VALUES (?,?,'android',UTC_TIMESTAMP(3),UTC_TIMESTAMP(3),UTC_TIMESTAMP(3))
      ON DUPLICATE KEY UPDATE user_id=VALUES(user_id),platform='android',
        updated_at=UTC_TIMESTAMP(3),last_seen_at=UTC_TIMESTAMP(3)`,
      [req.user.id, registration]);
    res.sendStatus(204);
  });

  router.delete('/fcm-token', async (req, res) => {
    const registration = registrationId(req.body?.registrationId);
    await sql(db, 'DELETE FROM fcm_devices WHERE registration_id=? AND user_id=?',
      [registration, req.user.id]);
    res.sendStatus(204);
  });

  return router;
}
