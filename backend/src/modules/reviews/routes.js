import { Router } from 'express';
import { choice, conflict, id, invalid, missing, number, text } from '../../errors.js';
import { one, sql, transaction } from '../../db/index.js';
import { photo, receiveReviewPhoto, sendPhoto } from '../../photos.js';
import { notify } from '../notifications/routes.js';

const fields = `SELECT v.id,v.booking_id,v.kos_id AS property_id,v.rating AS stars,v.komentar AS comment,
  EXISTS(SELECT 1 FROM ulasan_foto f WHERE f.ulasan_id=v.id AND f.photo IS NOT NULL) AS has_photo,
  v.created_at,v.updated_at,u.nama AS reviewer,p.nama AS property_name
  FROM ulasan v JOIN users u ON u.id=v.user_id JOIN kos p ON p.id=v.kos_id `;

async function savePhoto(db, reviewId, attachment) {
  await sql(db, 'DELETE FROM ulasan_foto WHERE ulasan_id=?', [reviewId]);
  if (attachment) await sql(db, 'INSERT INTO ulasan_foto (ulasan_id,path,mime,photo) VALUES (?,?,?,?)',
    [reviewId, attachment.name, attachment.mime, attachment.bytes]);
}

function normalizeComment(comment) {
  return (comment ?? '').trim().replace(/\s+/g, ' ').toLowerCase();
}

async function ensureUniqueComment(db, userId, propertyId, comment, reviewId = 0) {
  const previous = await sql(db,
    'SELECT komentar FROM ulasan WHERE user_id=? AND kos_id=? AND id<>? FOR UPDATE',
    [userId, propertyId, reviewId]);
  const normalized = normalizeComment(comment);
  if (previous.some(review => normalizeComment(review.komentar) === normalized)) {
    throw conflict('Kamu sudah pernah mengirim ulasan yang sama untuk kos ini.');
  }
}

export function reviewRoutes(db, currentDate) {
  const router = Router();
  router.get('/mine', async (req, res) => {
    res.json(await sql(db, fields + 'WHERE v.user_id=? ORDER BY v.updated_at DESC,v.id DESC LIMIT 150', [req.user.id]));
  });
  router.get('/compare', async (req, res) => {
    const propertyIds = [id(req.query.first), id(req.query.second)];
    if (propertyIds[0] === propertyIds[1]) throw invalid('Pilih dua kos yang berbeda.');
    // Aggregate both properties in one query, including properties without reviews.
    const rows = await sql(db, `SELECT p.id,p.nama AS name,v.rating,COUNT(v.id) AS count
      FROM kos p LEFT JOIN ulasan v ON v.kos_id=p.id
      WHERE p.aktif=1 AND p.id IN (?,?) GROUP BY p.id,p.nama,v.rating`, propertyIds);
    const properties = propertyIds.map(propertyId => {
      const ratings = rows.filter(row => Number(row.id) === propertyId);
      if (!ratings.length) throw missing('Salah satu kos tidak ditemukan atau sudah tidak aktif.');
      const counts = Array.from({ length: 5 }, (_, index) =>
        Number(ratings.find(row => Number(row.rating) === index + 1)?.count ?? 0));
      const total = counts.reduce((sum, count) => sum + count, 0);
      const positiveCount = counts[3] + counts[4];
      return {
        id: propertyId, name: ratings[0].name, counts, total,
        rating: total ? Number((counts.reduce((sum, count, index) => sum + count * (index + 1), 0) / total).toFixed(2)) : null,
        positive_count: positiveCount,
        positive_percentage: total ? Number((positiveCount / total * 100).toFixed(1)) : null,
      };
    });
    const [first, second] = properties;
    const comparable = first.total > 0 && second.total > 0;
    res.json({
      properties, comparable,
      higher_rated_property_id: !comparable || first.rating === second.rating
        ? null : (first.rating > second.rating ? first.id : second.id),
      rating_difference: comparable ? Number(Math.abs(first.rating - second.rating).toFixed(2)) : null,
      positive_percentage_difference: comparable
        ? Number(Math.abs(first.positive_percentage - second.positive_percentage).toFixed(1)) : null,
    });
  });
  router.get('/property/:id', async (req, res) => {
    const propertyId = id(req.params.id);
    if (!await one(db, 'SELECT id FROM kos WHERE id=? AND aktif=1', [propertyId])) throw missing('Kos tidak ditemukan.');
    const stars = req.query.stars === undefined ? null : number(req.query.stars, 'Bintang', 1, 5);
    const sort = req.query.sort === undefined ? 'recent' : choice(req.query.sort, ['recent', 'highest', 'lowest'], 'Urutan');
    const search = text(req.query.q ?? '', 'Kata kunci pencarian', 100, 0);
    const ratingOrder = { recent: '', highest: 'v.rating DESC,', lowest: 'v.rating ASC,' };
    const values = stars === null ? [propertyId] : [propertyId, stars];
    if (search) values.push(search);
    const reviews = await sql(db, fields + 'WHERE v.kos_id=? ' + (stars === null ? '' : 'AND v.rating=? ') +
      (search ? 'AND LOCATE(LOWER(?),LOWER(v.komentar))>0 ' : '') +
      'ORDER BY ' + ratingOrder[sort] + 'v.created_at DESC,v.id DESC LIMIT 100', values);
    const summary = await sql(db, 'SELECT rating,COUNT(*) AS count FROM ulasan WHERE kos_id=? GROUP BY rating', [propertyId]);
    const counts = Array.from({ length: 5 }, (_, index) => summary.find(row => row.rating === index + 1)?.count ?? 0);
    const total = counts.reduce((a, b) => a + b, 0);
    const rating = total ? Number((counts.reduce((n, count, index) => n + count * (index + 1), 0) / total).toFixed(1)) : null;
    res.json({ reviews, counts, total, rating });
  });
  router.get('/:id/photo', async (req, res) => {
    sendPhoto(res, await one(db, 'SELECT f.mime,f.photo FROM ulasan_foto f JOIN ulasan v ON v.id=f.ulasan_id JOIN kos p ON p.id=v.kos_id WHERE v.id=? AND (p.aktif=1 OR v.user_id=?) AND f.photo IS NOT NULL ORDER BY f.id LIMIT 1',
      [id(req.params.id), req.user.id]));
  });
  router.post('/', receiveReviewPhoto, async (req, res) => {
    const bookingId = id(req.body?.booking_id);
    const stars = number(req.body?.stars, 'Bintang', 1, 5);
    const comment = text(req.body?.comment, 'Komentar', 500, 10);
    const attachment = photo(req.file);
    const reviewId = await transaction(db, async conn => {
      // Serialize this user's submissions, including reviews for different bookings.
      await one(conn, 'SELECT id FROM users WHERE id=? FOR UPDATE', [req.user.id]);
      const booking = await one(conn, `SELECT b.id,r.kos_id FROM booking b JOIN kamar r ON r.id=b.kamar_id
        WHERE b.id=? AND b.user_id=? AND b.status IN ('disetujui','selesai') AND COALESCE(b.checkout_on,b.tgl_selesai)<=? FOR UPDATE`,
        [bookingId, req.user.id, currentDate()]);
      if (!booking) throw conflict('Ulasan tersedia setelah masa sewa berakhir.');
      if (await one(conn, 'SELECT id FROM ulasan WHERE booking_id=?', [bookingId])) throw conflict('Booking ini sudah diulas.');
      await ensureUniqueComment(conn, req.user.id, booking.kos_id, comment);
      const result = await sql(conn, 'INSERT INTO ulasan (booking_id,user_id,kos_id,rating,komentar) VALUES (?,?,?,?,?)',
        [bookingId, req.user.id, booking.kos_id, stars, comment]);
      if (attachment) await savePhoto(conn, result.insertId, attachment);
      return result.insertId;
    });
    res.status(201).json(await one(db, fields + 'WHERE v.id=?', [reviewId]));
  });
  router.patch('/:id', receiveReviewPhoto, async (req, res) => {
    const reviewId = id(req.params.id);
    const stars = number(req.body?.stars, 'Bintang', 1, 5);
    const comment = text(req.body?.comment, 'Komentar', 500, 10);
    const attachment = photo(req.file);
    await transaction(db, async conn => {
      await one(conn, 'SELECT id FROM users WHERE id=? FOR UPDATE', [req.user.id]);
      const review = await one(conn, 'SELECT kos_id FROM ulasan WHERE id=? AND user_id=? FOR UPDATE',
        [reviewId, req.user.id]);
      if (!review) throw missing('Ulasan tidak ditemukan.');
      await ensureUniqueComment(conn, req.user.id, review.kos_id, comment, reviewId);
      const result = await sql(conn, 'UPDATE ulasan SET rating=?,komentar=?,updated_at=UTC_TIMESTAMP(3) WHERE id=? AND user_id=?',
        [stars, comment, reviewId, req.user.id]);
      if (!result.affectedRows) throw missing('Ulasan tidak ditemukan.');
      if (attachment || req.body?.remove_photo === 'true') await savePhoto(conn, reviewId, attachment);
    });
    res.sendStatus(204);
  });
  router.delete('/:id', async (req, res) => {
    const result = await sql(db, 'DELETE FROM ulasan WHERE id=? AND user_id=?', [id(req.params.id), req.user.id]);
    if (!result.affectedRows) throw missing('Ulasan tidak ditemukan.');
    res.sendStatus(204);
  });
  return router;
}

export async function remindReviews(db, current) {
  const bookings = await sql(db, `SELECT b.id,b.user_id,p.nama AS name FROM booking b JOIN kamar r ON r.id=b.kamar_id
    JOIN kos p ON p.id=r.kos_id WHERE b.status IN ('disetujui','selesai') AND COALESCE(b.checkout_on,b.tgl_selesai)<=?
    AND NOT EXISTS (SELECT 1 FROM ulasan v WHERE v.booking_id=b.id)
    AND NOT EXISTS (SELECT 1 FROM notifications n JOIN fcm_outbox o ON o.notification_id=n.id
      WHERE n.user_id=b.user_id AND n.event_key=CONCAT('review:',b.id)) ORDER BY b.id LIMIT 100`, [current]);
  for (const booking of bookings) {
    // Store the inbox reminder and its push job together; an interrupted run can retry safely.
    await transaction(db, conn => notify(conn, booking.user_id, 'reviews', booking.id, 'Ceritakan pengalamanmu',
      'Masa sewa ' + booking.name + ' berakhir. Bagikan pengalamanmu melalui ulasan.', 'review:' + booking.id));
  }
}
