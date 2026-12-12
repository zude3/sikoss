import { Router } from 'express';
import { one } from '../../db/index.js';

const currency = new Intl.NumberFormat('id-ID', {
  style: 'currency',
  currency: 'IDR',
  maximumFractionDigits: 0,
});

function escapeHtml(value) {
  return String(value ?? '')
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&#39;');
}

function page(title, body, preview = '') {
  return `<!doctype html>
<html lang="id">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>${escapeHtml(title)} · SiKos</title>
  ${preview}
  <link rel="stylesheet" href="/iklan/kos.css">
</head>
<body>
  <main>
    <p class="brand">SiKos</p>
    ${body}
  </main>
</body>
</html>`;
}

export function listingRoutes(db) {
  const router = Router();
  router.get('/kos.css', (_req, res) => res.type('css').send(`
    :root { font-family: system-ui, sans-serif; color: #10253a; background: #eff9f9; }
    body { margin: 0; padding: clamp(1rem, 5vw, 3rem); }
    main { max-width: 36rem; margin: auto; padding: clamp(1.25rem, 5vw, 2.5rem);
      background: white; border: 1px solid #cce5e6; border-radius: 1rem; overflow-wrap: anywhere; }
    .brand { color: #007b7d; font-weight: 800; }
    h1 { line-height: 1.2; margin: .6rem 0; }
    p { line-height: 1.6; }
    .description { white-space: pre-line; }
    a { display: inline-block; background: #007577; color: white; padding: .75rem 1rem;
      border-radius: .55rem; font-weight: 650; text-decoration: none; }
    a:focus-visible { outline: 3px solid #10253a; outline-offset: 3px; }
  `));

  router.get('/kos/:id', async (req, res) => {
    const rawId = req.params.id;
    const id = /^[1-9][0-9]{0,9}$/.test(rawId) ? Number(rawId) : 0;
    const property = id > 0 && id <= 4294967295
      ? await one(db, `SELECT p.nama AS name, p.alamat AS address, p.deskripsi AS description,
            p.lat, p.lng, (SELECT MIN(r.harga) FROM kamar r WHERE r.kos_id=p.id) AS price
          FROM kos p WHERE p.aktif=1 AND p.id=?`, [id])
      : null;
    if (!property) {
      return res.status(404).type('html').send(page('Kos tidak ditemukan',
        '<h1>Kos tidak ditemukan</h1><p>Iklan ini mungkin sudah tidak tersedia.</p>'));
    }

    const { name, address, description, price, lat, lng } = property;
    const priceLabel = price == null ? '' : `Mulai ${currency.format(price)} per bulan`;
    const maps = new URL('https://www.google.com/maps/search/');
    maps.searchParams.set('api', '1');
    maps.searchParams.set('query', lat == null || lng == null ? address : `${lat},${lng}`);
    const meta = `
      <meta property="og:type" content="website">
      <meta property="og:site_name" content="SiKos">
      <meta property="og:title" content="${escapeHtml(name)}">
      <meta property="og:description" content="${escapeHtml([priceLabel, address].filter(Boolean).join(' · '))}">`;
    return res.type('html').send(page(name, `
      <h1>${escapeHtml(name)}</h1>
      <p>${escapeHtml(address)}</p>
      ${priceLabel ? `<p><strong>${escapeHtml(priceLabel)}</strong></p>` : ''}
      ${description ? `<p class="description">${escapeHtml(description)}</p>` : ''}
      <a href="${escapeHtml(maps.href)}">Lihat lokasi di peta</a>`, meta));
  });
  return router;
}
