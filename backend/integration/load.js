import assert from 'node:assert/strict';
import { once } from 'node:events';
import { randomBytes } from 'node:crypto';
import { createApp } from '../src/app.js';
import { config } from '../src/config.js';
import { createPool, one, sql, transaction } from '../src/db/index.js';
import { hashPassword, newToken, tokenHash } from '../src/modules/auth/password.js';

assert.match(process.env.DB_NAME ?? '', /^sikos_test(?:_[a-z0-9]+)?$/, 'Use an isolated seeded sikos_test database.');
const cfg = config();
const db = createPool();
const prefix = 'load-' + randomBytes(6).toString('hex') + '-';
const sample = Array.from({ length: 500 }, (_, index) => ({
  email: prefix + index + '@sikos.test',
  token: newToken(),
}));
const emails = sample.map(user => user.email);
const emailPlaceholders = emails.map(() => '?').join(',');
let server;
try {
  const catalog = await one(db, 'SELECT COUNT(*) AS count FROM kos');
  assert.ok(catalog.count >= 100, 'Seed at least 100 properties.');
  const password = await hashPassword(randomBytes(32).toString('base64url'));
  await transaction(db, async conn => {
    await sql(conn, 'INSERT INTO users (nama,email,password_hash) VALUES ' + sample.map(() => '(?,?,?)').join(','),
      sample.flatMap(user => ['SiKos load test', user.email, password]));
    const rows = await sql(conn, 'SELECT id,email FROM users WHERE email IN (' + emailPlaceholders + ')', emails);
    const ids = new Map(rows.map(row => [row.email, row.id]));
    await sql(conn, 'INSERT INTO sessions (token_hash,user_id,expires_at) VALUES ' +
      sample.map(() => '(?,?,UTC_TIMESTAMP(3) + INTERVAL 1 HOUR)').join(','),
      sample.flatMap(user => [tokenHash(user.token), ids.get(user.email)]));
  });
  server = createApp(db, cfg).listen(0, '127.0.0.1');
  await once(server, 'listening');
  const url = 'http://127.0.0.1:' + server.address().port + '/api/catalog/properties?q=Seturan';
  const measurements = [];
  let failed = 0;
  for (let start = 0; start < sample.length; start += 20) {
    await Promise.all(sample.slice(start, start + 20).map(async user => {
      const since = performance.now();
      try {
        const response = await fetch(url, { headers: { Authorization: 'Bearer ' + user.token }, signal: AbortSignal.timeout(10000) });
        const result = await response.json();
        if (!response.ok || !Array.isArray(result) || result.length === 0) failed++;
      } catch {
        failed++;
      } finally {
        measurements.push(performance.now() - since);
      }
    }));
  }
  measurements.sort((a, b) => a - b);
  const maximum = Math.round(measurements.at(-1));
  console.log(JSON.stringify({
    catalog: catalog.count,
    users: sample.length,
    parallel: 20,
    failed,
    p95Ms: Math.round(measurements[Math.ceil(measurements.length * 0.95) - 1]),
    maxMs: maximum,
  }));
  assert.equal(failed, 0);
  assert.ok(maximum <= 3000, 'Maximum search time exceeded 3 seconds.');
} finally {
  if (server) await new Promise(resolve => server.close(resolve));
  try {
    await sql(db, 'DELETE FROM users WHERE email IN (' + emailPlaceholders + ')', emails);
  } finally {
    await db.end();
  }
}
