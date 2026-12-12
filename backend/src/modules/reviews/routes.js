import { Router } from 'express';
import { choice, conflict, id, missing, number, text } from '../../errors.js';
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

export function reviewRoutes(db, currentDate) {
  const router = Router();
  router.get('/mine', async (req, res) => {
    res.json(await sql(db, fields + 'WHERE v.user_id=? ORDER BY v.updated_at DESC,v.id DESC LIMIT 150', [req.user.id]));
  });
  router.get('/property/:id', async (req, res) => {
    const propertyId = id(req.params.id);
    if (!await one(db, 'SELECT id FROM kos WHERE id=? AND aktif=1', [propertyId])) throw missing('Kos tidak ditemukan.');
    const stars = req.query.stars === undefined ? null : number(req.query.stars, 'Bintang', 1, 5);
    const sort = req.query.sort === undefined ? 'recent' : choice(req.query.sort, ['recent', 'highest', 'lowest'], 'Urutan');
    const ratingOrder = { recent: '', highest: 'v.rating DESC,', lowest: 'v.rating ASC,' };
    const values = stars === null ? [propertyId] : [propertyId, stars];
    const reviews = await sql(db, fields + 'WHERE v.kos_id=? ' + (stars === null ? '' : 'AND v.rating=? ') +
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
      const booking = await one(conn, `SELECT b.id,r.kos_id FROM booking b JOIN kamar r ON r.id=b.kamar_id
        WHERE b.id=? AND b.user_id=? AND b.status IN ('disetujui','selesai') AND b.tgl_selesai<=? FOR UPDATE`,
        [bookingId, req.user.id, currentDate()]);
      if (!booking) throw conflict('Ulasan tersedia setelah masa sewa berakhir.');
      if (await one(conn, 'SELECT id FROM ulasan WHERE booking_id=?', [bookingId])) throw conflict('Booking ini sudah diulas.');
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
    JOIN kos p ON p.id=r.kos_id WHERE b.status IN ('disetujui','selesai') AND b.tgl_selesai<=?
    AND NOT EXISTS (SELECT 1 FROM ulasan v WHERE v.booking_id=b.id)
    AND NOT EXISTS (SELECT 1 FROM notifications n WHERE n.user_id=b.user_id AND n.event_key=CONCAT('review:',b.id)) ORDER BY b.id LIMIT 100`, [current]);
  for (const booking of bookings) {
    await notify(db, booking.user_id, 'reviews', booking.id, 'Ceritakan pengalamanmu',
      'Masa sewa ' + booking.name + ' berakhir. Kamu bisa mengirim ulasan.', 'review:' + booking.id);
  }
}
