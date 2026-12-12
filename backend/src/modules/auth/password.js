import { randomBytes, scrypt, timingSafeEqual, createHash } from 'node:crypto';
import { promisify } from 'node:util';

const derive = promisify(scrypt);

export async function hashPassword(password) {
  const salt = randomBytes(16).toString('hex');
  return salt + ':' + (await derive(password, salt, 64)).toString('hex');
}

export async function checkPassword(password, hash) {
  const validHash = typeof hash === 'string' && /^[a-f0-9]{32}:[a-f0-9]{128}$/.test(hash);
  const [salt, expected] = (validHash ? hash : 'sikos-invalid-login:' + '0'.repeat(128)).split(':');
  const equal = timingSafeEqual(await derive(password, salt, 64), Buffer.from(expected, 'hex'));
  return validHash && equal;
}

export function tokenHash(token) {
  return createHash('sha256').update(token).digest('hex');
}

export function newToken() {
  return randomBytes(32).toString('base64url');
}
