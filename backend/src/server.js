import { createApp } from './app.js';
import { config } from './config.js';
import { createPool, one } from './db/index.js';
import { startJobs } from './jobs.js';

const cfg = config();
const db = createPool();
try {
  await one(db, 'SELECT 1 FROM schema_migrations LIMIT 1');
  await one(db, 'SELECT decision_due_at_v2 FROM booking_modul2 LIMIT 0');
} catch (error) {
  console.error('Koneksi atau skema MySQL belum siap:', error.code ?? error.name, '| Jalankan npm run migrate setelah konfigurasi.');
  await db.end();
  process.exit(1);
}
const server = createApp(db, cfg).listen(cfg.port, cfg.host, () => {
  console.log('SiKos API mendengarkan pada ' + cfg.host + ':' + cfg.port);
});
server.requestTimeout = 30000;
const stopJobs = startJobs(db, cfg);
let stopping = false;
async function stop() {
  if (stopping) return;
  stopping = true;
  const closed = new Promise(resolve => server.close(resolve));
  await stopJobs();
  await closed;
  await db.end();
}
process.on('SIGINT', stop);
process.on('SIGTERM', stop);
server.on('error', error => {
  console.error('Server gagal dimulai:', error.code ?? error.name);
  process.exitCode = 1;
  void stop();
});
