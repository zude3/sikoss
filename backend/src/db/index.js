import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import mysql from 'mysql2/promise';

const backendDirectory = fileURLToPath(new URL('../../', import.meta.url));

// Keep prepared deadline values at the precision used by MySQL and TiDB columns.
export const secondsFromNowSql = 'CAST(TIMESTAMPADD(SECOND,CAST(? AS SIGNED),UTC_TIMESTAMP(3)) AS DATETIME(3))';

export function createPool(env = process.env) {
  for (const key of ['DB_HOST', 'DB_NAME', 'DB_USER', 'DB_PASSWORD']) {
    if (!env[key]) throw new Error(key + ' belum diisi di backend/.env.');
  }
  const host = env.DB_HOST;
  const caPath = resolve(backendDirectory, env.DB_CA_PATH || env.DB_SSL_CA || 'certs/ca.pem');
  const ssl = env.DB_SSL === 'false' ? undefined : {
    ca: readFileSync(caPath),
    rejectUnauthorized: true,
    verifyIdentity: true,
  };
  if (!ssl && !['localhost', '127.0.0.1', '::1'].includes(host)) {
    throw new Error('TLS wajib untuk MySQL di luar localhost.');
  }
  return mysql.createPool({
    host,
    port: Number(env.DB_PORT || 3306),
    database: env.DB_NAME,
    user: env.DB_USER,
    password: env.DB_PASSWORD,
    dateStrings: true,
    decimalNumbers: true,
    timezone: 'Z',
    ssl,
    connectionLimit: 5,
    queueLimit: 40,
    connectTimeout: 10000,
    charset: 'utf8mb4',
  });
}

export async function sql(db, statement, params = []) {
  const [result] = await db.execute(statement, params);
  return result;
}

export async function one(db, statement, params = []) {
  const rows = await sql(db, statement, params);
  return rows[0] ?? null;
}

export async function transaction(pool, work) {
  const conn = await pool.getConnection();
  try {
    // Availability checks must see commits made while waiting for the room-type lock.
    await conn.query('SET TRANSACTION ISOLATION LEVEL READ COMMITTED');
    await conn.beginTransaction();
    const result = await work(conn);
    await conn.commit();
    return result;
  } catch (error) {
    await conn.rollback();
    throw error;
  } finally {
    conn.release();
  }
}
