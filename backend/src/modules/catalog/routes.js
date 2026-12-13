import { createHash } from 'node:crypto';
import { Router } from 'express';
import { id, choice, conflict, invalid, missing, number, text } from '../../errors.js';
import { one, sql, transaction } from '../../db/index.js';
import { addDays, today } from '../booking/calendar.js';
import { notify } from '../notifications/routes.js';

const available = `r.tersedia=1 AND NOT EXISTS(
  SELECT 1 FROM booking b WHERE b.kamar_id=r.id AND b.status IN ('disetujui','selesai')
  AND b.tgl_mulai<? AND COALESCE(b.checkout_on,b.tgl_selesai)>?
  AND b.tgl_mulai<COALESCE(b.checkout_on,b.tgl_selesai)
)`;

const catalog = `SELECT p.id,p.nama AS name,p.alamat AS area,p.alamat AS address,
  p.deskripsi AS description,p.lat,p.lng,p.nama_pemilik AS owner_name,p.kontak_pemilik AS owner_phone,
  (SELECT MIN(r.harga) FROM kamar r WHERE r.kos_id=p.id) AS price,
  (SELECT COUNT(*) FROM kamar r WHERE r.kos_id=p.id AND ` + available + `) AS available,
  (SELECT ROUND(AVG(v.rating),1) FROM ulasan v WHERE v.kos_id=p.id) AS rating,
  (SELECT COUNT(*) FROM ulasan v WHERE v.kos_id=p.id) AS review_count,
  (SELECT JSON_ARRAYAGG(f.nama) FROM kos_fasilitas kf JOIN fasilitas f ON f.id=kf.fasilitas_id WHERE kf.kos_id=p.id) AS facilities,
  (SELECT JSON_ARRAYAGG(JSON_OBJECT('path',f.path,'position',f.urutan,'id',f.id)) FROM kos_foto f WHERE f.kos_id=p.id) AS photos,
  f.alerts AS favorite_alerts FROM kos p LEFT JOIN favorit f ON f.kos_id=p.id AND f.user_id=? `;

function toProperty(row) {
  const photos = typeof row.photos === 'string' ? JSON.parse(row.photos) : row.photos;
  const facilities = typeof row.facilities === 'string' ? JSON.parse(row.facilities) : row.facilities;
  return { ...row, facilities: facilities ?? [],
    photos: (photos ?? []).sort((a, b) => a.position - b.position || a.id - b.id).map(item => item.path) };
}

function dates(current) {
  return [addDays(current, 1), current];
}

async function findProperty(db, current, propertyId, userId = null) {
  const row = await one(db, catalog + 'WHERE p.aktif=1 AND p.id=?', [...dates(current), userId, propertyId]);
  if (!row) return null;
  const rooms = await sql(db, `SELECT r.id,r.nomor AS name,r.harga AS price,
    IF(` + available + `,1,0) AS available FROM kamar r WHERE r.kos_id=? ORDER BY r.nomor,r.id`, [...dates(current), propertyId]);
  return { ...toProperty(row), room_types: rooms };
}

function distance(lat, lng, property) {
  const radians = Math.PI / 180;
  const a = Math.sin((property.lat - lat) * radians / 2) ** 2 +
    Math.cos(lat * radians) * Math.cos(property.lat * radians) * Math.sin((property.lng - lng) * radians / 2) ** 2;
  return 6371 * 2 * Math.asin(Math.sqrt(Math.min(1, a)));
}

function searchCriteria(input = {}) {
  const sort = choice(input.sort ?? 'name', ['name', 'price', 'distance'], 'Urutan');
  const min = input.min == null || input.min === '' ? null : number(input.min, 'Harga minimum', 0, 100000000);
  const max = input.max == null || input.max === '' ? null : number(input.max, 'Harga maksimum', min ?? 0, 100000000);
  const values = input.facilities ?? [];
  const facilities = Array.isArray(values) ? values : text(values, 'Fasilitas', 240, 0).split(',').filter(Boolean);
  const selected = [...new Set(facilities.map(value => text(value, 'Fasilitas', 60)))].sort();
  if (selected.join(',').length > 240) throw invalid('Pilihan fasilitas terlalu panjang.');
  return { min, max, facilities: selected, sort };
}

function readCriteria(value) {
  return (typeof value === 'string' ? JSON.parse(value) : value) ?? searchCriteria();
}

async function saveHistory(db, userId, keyword, input, historyId = null) {
  await transaction(db, async conn => {
    await one(conn, 'SELECT id FROM users WHERE id=? FOR UPDATE', [userId]);
    const current = historyId === null ? null : await one(conn,
      'SELECT criteria FROM riwayat_pencarian WHERE id=? AND user_id=? FOR UPDATE', [historyId, userId]);
    if (historyId !== null && !current) throw missing('Riwayat pencarian tidak ditemukan.');
    const criteria = searchCriteria(input ?? readCriteria(current?.criteria));
    if (!keyword && criteria.min === null && criteria.max === null && !criteria.facilities.length && criteria.sort === 'name') {
      if (historyId !== null) throw invalid('Isi kata kunci atau pilih kriteria pencarian.');
      return;
    }
    const json = JSON.stringify(criteria);
    const hash = createHash('sha256').update(JSON.stringify([keyword.toLowerCase(), criteria])).digest('hex');
    const duplicate = await one(conn,
      'SELECT id FROM riwayat_pencarian WHERE user_id=? AND criteria_hash=? LIMIT 1', [userId, hash]);
    if (duplicate && historyId !== null && duplicate.id !== historyId) throw conflict('Kriteria pencarian ini sudah tersimpan.');
    const savedId = historyId ?? duplicate?.id;
    if (savedId) {
      await sql(conn, 'UPDATE riwayat_pencarian SET kata_kunci=?,criteria=?,criteria_hash=?,searched_at=UTC_TIMESTAMP(3) WHERE id=?',
        [keyword, json, hash, savedId]);
    } else {
      await sql(conn, 'INSERT INTO riwayat_pencarian (user_id,kata_kunci,criteria,criteria_hash,searched_at) VALUES (?,?,?,?,UTC_TIMESTAMP(3))',
        [userId, keyword, json, hash]);
    }
  });
}

export function catalogRoutes(db, cfg) {
  const router = Router();
  router.get('/properties', async (req, res) => {
    const q = req.query.q === undefined ? '' : text(req.query.q, 'Pencarian', 100, 0);
    const criteria = searchCriteria(req.query);
    const { sort, min, max, facilities } = criteria;
    const lat = req.query.lat === undefined ? null : number(req.query.lat, 'Latitude', -90, 90, false);
    const lng = req.query.lng === undefined ? null : number(req.query.lng, 'Longitude', -180, 180, false);
    if ((lat === null) !== (lng === null) || (sort === 'distance' && lat === null)) throw invalid('Aktifkan lokasi untuk mengurutkan berdasarkan jarak.');
    const conditions = ['p.aktif=1', 'EXISTS (SELECT 1 FROM kamar r WHERE r.kos_id=p.id AND r.harga BETWEEN ? AND ?)'];
    const values = [...dates(today(cfg.timeZone)), req.user.id, min ?? 0, max ?? 100000000];
    if (q) {
      conditions.push("LOCATE(LOWER(?),LOWER(CONCAT_WS(' ',p.nama,p.alamat)))>0");
      values.push(q);
    }
    for (const facility of facilities) {
      conditions.push('EXISTS (SELECT 1 FROM kos_fasilitas kf JOIN fasilitas fa ON fa.id=kf.fasilitas_id WHERE kf.kos_id=p.id AND fa.nama=?)');
      values.push(facility);
    }
    const rows = await sql(db, catalog + 'WHERE ' + conditions.join(' AND ') + ' ORDER BY p.nama,p.id', values);
    const result = rows.map(row => ({ ...toProperty(row), distance_km: lat === null ? null : distance(lat, lng, row) }));
    if (sort === 'price') result.sort((a, b) => a.price - b.price);
    if (sort === 'distance') result.sort((a, b) => a.distance_km - b.distance_km);
    if (req.query.record === '1') await saveHistory(db, req.user.id, q, criteria);
    res.json(result);
  });
  router.get('/properties/:id', async (req, res) => {
    const property = await findProperty(db, today(cfg.timeZone), id(req.params.id), req.user.id);
    if (!property) throw missing('Kos tidak ditemukan.');
    res.json(property);
  });
  router.get('/favorites', async (req, res) => {
    const rows = await sql(db, catalog + 'WHERE p.aktif=1 AND f.id IS NOT NULL ORDER BY p.nama,p.id',
      [...dates(today(cfg.timeZone)), req.user.id]);
    res.json(rows.map(toProperty));
  });
  router.put('/favorites/:id', async (req, res) => {
    const propertyId = id(req.params.id);
    const alerts = req.body?.alerts ?? true;
    if (typeof alerts !== 'boolean') throw invalid('Pengaturan pengingat tidak valid.');
    const property = await findProperty(db, today(cfg.timeZone), propertyId, req.user.id);
    if (!property) throw missing('Kos tidak ditemukan.');
    await sql(db, 'INSERT INTO favorit (user_id,kos_id,alerts,was_available,checkout_was_available) VALUES (?,?,?,?,?) ON DUPLICATE KEY UPDATE alerts=?',
      [req.user.id, propertyId, alerts, property.available > 0, property.available > 0, alerts]);
    res.sendStatus(204);
  });
  router.delete('/favorites/:id', async (req, res) => {
    await sql(db, 'DELETE FROM favorit WHERE user_id=? AND kos_id=?', [req.user.id, id(req.params.id)]);
    res.sendStatus(204);
  });
  router.get('/facilities', async (_req, res) => {
    res.json(await sql(db, 'SELECT nama AS name FROM fasilitas ORDER BY nama'));
  });
  router.get('/history', async (req, res) => {
    const rows = await sql(db, 'SELECT id,kata_kunci AS keyword,criteria,COALESCE(searched_at,created_at) AS searched_at FROM riwayat_pencarian WHERE user_id=? ORDER BY searched_at DESC,id DESC LIMIT 30', [req.user.id]);
    res.json(rows.map(row => ({ ...row, criteria: readCriteria(row.criteria) })));
  });
  router.patch('/history/:id', async (req, res) => {
    await saveHistory(db, req.user.id, text(req.body?.keyword, 'Kata kunci', 100, 0), req.body?.criteria, id(req.params.id));
    res.sendStatus(204);
  });
  router.delete('/history/:id', async (req, res) => {
    await sql(db, 'DELETE FROM riwayat_pencarian WHERE user_id=? AND id=?', [req.user.id, id(req.params.id)]);
    res.sendStatus(204);
  });
  router.delete('/history', async (req, res) => {
    await sql(db, 'DELETE FROM riwayat_pencarian WHERE user_id=?', [req.user.id]);
    res.sendStatus(204);
  });
  return router;
}

function legacyProperty(row) {
  return {
    id: row.id, nama: row.name, alamat: row.address, lat: row.lat, lng: row.lng,
    deskripsi: row.description, nama_pemilik: row.owner_name, kontak_pemilik: row.owner_phone,
    rata_rata_rating: row.rating, jumlah_ulasan: row.review_count, fasilitas: row.facilities,
  };
}

export function legacyKosRoutes(db, cfg) {
  const router = Router();
  router.get('/', async (_req, res) => {
    const rows = await sql(db, catalog + 'WHERE p.aktif=1 ORDER BY p.id', [...dates(today(cfg.timeZone)), null]);
    res.json(rows.map(toProperty).map(row => ({ ...legacyProperty(row), harga_mulai: row.price,
      kamar_tersedia: row.available, foto_utama: row.photos[0] ?? null })));
  });
  router.get('/:id', async (req, res) => {
    const propertyId = Number(req.params.id);
    if (!Number.isInteger(propertyId) || propertyId <= 0 || propertyId > 4294967295) return res.status(400).json({ message: 'ID kos tidak valid' });
    const row = await findProperty(db, today(cfg.timeZone), propertyId);
    if (!row) return res.status(404).json({ message: 'Kos tidak ditemukan' });
    res.json({ ...legacyProperty(row), foto: row.photos,
      kamar: row.room_types.map(room => ({ id: room.id, nomor: room.name, harga: room.price, tersedia: Boolean(room.available) })) });
  });
  return router;
}

export async function refreshFavorites(db, current) {
  // Older workers can still update was_available using the original lease end.
  const stock = '(SELECT 1 FROM kamar r WHERE r.kos_id=p.id AND ' + available + ')';
  const rows = await sql(db, 'SELECT f.id,f.user_id,f.kos_id FROM favorit f JOIN kos p ON p.id=f.kos_id ' +
    'WHERE p.aktif=1 AND (f.checkout_was_available IS NULL OR f.checkout_was_available<>EXISTS ' + stock + ')', dates(current));
  for (const candidate of rows) {
    await transaction(db, async conn => {
      const favorite = await one(conn, 'SELECT alerts,checkout_was_available FROM favorit WHERE id=? FOR UPDATE', [candidate.id]);
      if (!favorite) return;
      const property = await one(conn, 'SELECT p.nama AS name,EXISTS ' + stock + ' AS is_available FROM kos p WHERE p.id=?', [...dates(current), candidate.kos_id]);
      if (!property || property.is_available === favorite.checkout_was_available) return;
      await sql(conn, 'UPDATE favorit SET checkout_was_available=? WHERE id=?', [property.is_available, candidate.id]);
      if (favorite.checkout_was_available === 0 && property.is_available && favorite.alerts) {
        await notify(conn, candidate.user_id, 'catalog', candidate.kos_id, 'Kamar favorit tersedia',
          property.name + ' kembali memiliki kamar tersedia.');
      }
    });
  }
}
