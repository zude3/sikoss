import express from 'express';
import helmet from 'helmet';
import multer from 'multer';
import { ApiError, missing } from './errors.js';
import { one } from './db/index.js';
import { authRoutes, requireUser } from './modules/auth/routes.js';
import { today } from './modules/booking/calendar.js';
import { bookingRoutes } from './modules/booking/routes.js';
import { catalogRoutes, legacyKosRoutes } from './modules/catalog/routes.js';
import { listingRoutes } from './modules/catalog/listing_routes.js';
import { billingRoutes } from './modules/billing/routes.js';
import { complaintRoutes } from './modules/complaints/routes.js';
import { reviewRoutes } from './modules/reviews/routes.js';
import { notificationRoutes } from './modules/notifications/routes.js';
import { deviceRoutes } from './modules/devices/routes.js';

export function createApp(db, cfg) {
  const app = express();
  app.set('trust proxy', 1);
  const currentDate = () => today(cfg.timeZone);
  app.disable('x-powered-by');
  app.use(helmet());
  app.use(express.json({ limit: '64kb' }));
  app.get('/health', async (_req, res) => {
    await one(db, 'SELECT 1 AS ok');
    res.header('Access-Control-Allow-Origin', '*').json({ ok: true, status: 'ok', database: 'terhubung' });
  });
  app.get('/.well-known/assetlinks.json', (_req, res) => {
    if (!cfg.androidLinkFingerprints?.length) {
      return res.sendStatus(404);
    }
    return res.json([{
      relation: ['delegate_permission/common.handle_all_urls'],
      target: {
        namespace: 'android_app',
        package_name: 'id.sikos.sikos',
        sha256_cert_fingerprints: cfg.androidLinkFingerprints,
      },
    }]);
  });
  app.use('/iklan', listingRoutes(db));
  app.use('/kos', (_req, res, next) => {
    res.header('Access-Control-Allow-Origin', '*');
    next();
  }, legacyKosRoutes(db, cfg));
  app.use('/api/auth', authRoutes(db));
  app.use('/api', requireUser(db));
  app.use('/api/catalog', catalogRoutes(db, cfg));
  app.use('/api/bookings', bookingRoutes(db, cfg));
  app.use('/api/bills', billingRoutes(db, cfg, currentDate));
  app.use('/api/complaints', complaintRoutes(db, cfg, currentDate));
  app.use('/api/reviews', reviewRoutes(db, currentDate));
  app.use('/api/notifications', notificationRoutes(db));
  app.use('/api/devices', deviceRoutes(db));
  app.use((_req, _res, next) => next(missing('Endpoint tidak ditemukan.')));
  app.use((error, req, res, next) => {
    if (res.headersSent) return next(error);
    if (error instanceof ApiError) {
      return res.status(error.status).json({ error: { code: error.code, message: error.message } });
    }
    if (error instanceof multer.MulterError || error.type === 'entity.too.large') {
      const message = req.originalUrl.startsWith('/api/complaints')
        ? 'Unggah maksimal 3 foto JPG atau PNG, masing-masing maksimum 5 MB.'
        : req.originalUrl.startsWith('/api/reviews')
          ? 'Unggah satu foto JPG atau PNG dengan ukuran maksimum 3 MB.'
          : 'Unggah satu foto JPG, PNG, atau WebP dengan ukuran maksimum 5 MB.';
      return res.status(413).json({ error: { code: 'UPLOAD_LIMIT', message } });
    }
    if (error.type === 'entity.parse.failed') {
      return res.status(400).json({ error: { code: 'INVALID_JSON', message: 'Format permintaan tidak valid.' } });
    }
    console.error('API error:', error.code ?? error.name);
    return res.status(500).json({ error: { code: 'SERVER_ERROR', message: 'Terjadi kesalahan server. Silakan coba lagi.' } });
  });
  return app;
}
