import { Router } from 'express';
import { rateLimit } from 'express-rate-limit';
import { ApiError, conflict, invalid, text } from '../../errors.js';
import { one, sql } from '../../db/index.js';
import { checkPassword, hashPassword, newToken, tokenHash } from './password.js';

function emailAddress(input) {
  const email = text(input, 'Email', 150).toLowerCase();
  if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) throw invalid('Masukkan alamat email yang valid.');
  return email;
}

function password(value, min) {
  if (typeof value !== 'string' || value.length < min || value.length > 128) {
    throw invalid('Kata sandi harus berisi ' + min + '–128 karakter.');
  }
  return value;
}

async function signIn(db, row) {
  const token = newToken();
  await sql(db, 'INSERT INTO sessions (token_hash,user_id,expires_at) VALUES (?,?,UTC_TIMESTAMP(3) + INTERVAL 7 DAY)',
    [tokenHash(token), row.id]);
  return { token, user: { id: row.id, name: row.name, email: row.email } };
}

export function requireUser(db) {
  return async (req, res, next) => {
    const token = req.get('authorization')?.match(/^Bearer ([A-Za-z0-9_-]{43})$/)?.[1];
    if (!token) throw new ApiError(401, 'UNAUTHENTICATED', 'Silakan masuk ke SiKos.');
    const hash = tokenHash(token);
    const user = await one(db, "SELECT u.id,u.nama AS name,u.email FROM sessions s JOIN users u ON s.user_id=u.id WHERE s.token_hash=? AND s.expires_at>UTC_TIMESTAMP(3) AND u.role='penyewa'", [hash]);
    if (!user) throw new ApiError(401, 'UNAUTHENTICATED', 'Sesi sudah berakhir. Masuk kembali.');
    req.user = user;
    req.sessionHash = hash;
    next();
  };
}

export function authRoutes(db) {
  const router = Router();
  const limiter = rateLimit({
    windowMs: 15 * 60 * 1000, limit: 20, standardHeaders: 'draft-8', legacyHeaders: false,
    message: { error: { code: 'RATE_LIMIT', message: 'Terlalu banyak percobaan. Coba lagi nanti.' } },
  });
  router.post('/register', limiter, async (req, res) => {
    const name = text(req.body?.name, 'Nama', 80, 2);
    const email = emailAddress(req.body?.email);
    const hash = await hashPassword(password(req.body?.password, 8));
    let inserted;
    try {
      inserted = await sql(db, "INSERT INTO users (nama,email,password_hash,role) VALUES (?,?,?,'penyewa')", [name, email, hash]);
    } catch (error) {
      if (error.code === 'ER_DUP_ENTRY') throw conflict('Email sudah terdaftar.');
      throw error;
    }
    res.status(201).json(await signIn(db, { id: inserted.insertId, name, email }));
  });
  router.post('/login', limiter, async (req, res) => {
    const email = emailAddress(req.body?.email);
    const secret = password(req.body?.password, 1);
    const user = await one(db, "SELECT id,nama AS name,email,password_hash FROM users WHERE email=? AND role='penyewa'", [email]);
    if (!await checkPassword(secret, user?.password_hash) || !user) {
      throw new ApiError(401, 'INVALID_CREDENTIALS', 'Email atau kata sandi tidak sesuai.');
    }
    res.json(await signIn(db, user));
  });
  router.get('/me', requireUser(db), (req, res) => res.json(req.user));
  router.post('/logout', requireUser(db), async (req, res) => {
    await sql(db, 'DELETE FROM sessions WHERE token_hash=?', [req.sessionHash]);
    res.sendStatus(204);
  });
  return router;
}
