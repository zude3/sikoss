import { readdir, readFile } from 'node:fs/promises';
import { createPool, one, sql } from './index.js';

const pool = createPool();
const directory = new URL('../../migrations/', import.meta.url);
const connection = await pool.getConnection().catch(async error => {
  await pool.end();
  throw error;
});
let locked = false;
try {
  const lock = await one(connection, "SELECT GET_LOCK(CONCAT('sikos:migrate:',DATABASE()), 15) AS acquired");
  locked = lock.acquired === 1;
  if (!locked) throw new Error('Migrasi sedang dijalankan oleh koneksi lain.');
  const columns = await sql(connection, "SELECT COLUMN_NAME FROM information_schema.COLUMNS WHERE TABLE_SCHEMA=DATABASE() AND TABLE_NAME='users'");
  if (columns.length && !columns.some(column => column.COLUMN_NAME === 'nama')) {
    throw new Error('Skema users berbeda dari skema SiKos. Gunakan database tim atau database uji baru.');
  }
  await connection.query('CREATE TABLE IF NOT EXISTS schema_migrations (version VARCHAR(120) PRIMARY KEY) ENGINE=InnoDB');
  const applied = new Set((await sql(connection, 'SELECT version FROM schema_migrations')).map(row => row.version));
  for (const name of (await readdir(directory)).sort()) {
    if (!name.endsWith('.sql') || applied.has(name)) continue;
    const source = await readFile(new URL(name, directory), 'utf8');
    for (const statement of source.split(/;\s*(?:\r?\n|$)/).map(item => item.trim()).filter(Boolean)) {
      const addition = statement.match(/^ALTER TABLE (\w+) ADD COLUMN (\w+)\s/i);
      if (addition && await one(connection, 'SELECT COLUMN_NAME FROM information_schema.COLUMNS WHERE TABLE_SCHEMA=DATABASE() AND TABLE_NAME=? AND COLUMN_NAME=?', addition.slice(1))) continue;
      await connection.query(statement);
    }
    await sql(connection, 'INSERT INTO schema_migrations (version) VALUES (?)', [name]);
    console.log('Migrasi:', name);
  }
} finally {
  try {
    if (locked) await connection.query("SELECT RELEASE_LOCK(CONCAT('sikos:migrate:',DATABASE()))");
  } finally {
    connection.release();
    await pool.end();
  }
}
