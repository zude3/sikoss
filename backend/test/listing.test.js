import assert from 'node:assert/strict';
import { test } from 'node:test';
import { createApp } from '../src/app.js';

test('shared listing and Android association are public and handle missing listings', async t => {
  const fingerprint = Array(32).fill('AB').join(':');
  const db = {
    async execute(statement, parameters) {
      assert.match(statement, /WHERE p\.aktif=1 AND p\.id=\?/);
      const [id] = parameters;
      assert.ok(Number.isInteger(id));
      return [id === 42 ? [{
        name: 'Kos <Melati>',
        description: 'Dekat kampus & pasar.',
        address: 'Padang',
        price: 750000,
        lat: -0.92,
        lng: 100.46,
      }] : []];
    },
  };
  const server = createApp(db, { androidLinkFingerprints: [fingerprint] }).listen(0, '127.0.0.1');
  await new Promise(resolve => server.once('listening', resolve));
  t.after(() => new Promise(resolve => server.close(resolve)));
  const base = `http://127.0.0.1:${server.address().port}`;

  const listing = await fetch(base + '/iklan/kos/42');
  assert.equal(listing.status, 200);
  assert.match(listing.headers.get('content-type'), /text\/html/);
  const html = await listing.text();
  assert.match(html, /<h1>Kos &lt;Melati&gt;<\/h1>/);
  assert.match(html, /Padang/);
  assert.match(html, /maps\/search/);
  assert.match(html, /property="og:title"/);

  for (const path of ['/iklan/kos/43', '/iklan/kos/invalid']) {
    const missing = await fetch(base + path);
    assert.equal(missing.status, 404);
    assert.match(await missing.text(), /Kos tidak ditemukan/);
  }
  const association = await fetch(base + '/.well-known/assetlinks.json', { redirect: 'error' });
  assert.equal(association.status, 200);
  assert.deepEqual((await association.json())[0].target, {
    namespace: 'android_app',
    package_name: 'id.sikos.sikos',
    sha256_cert_fingerprints: [fingerprint],
  });
});
