import { randomInt as cryptoRandomInt } from 'node:crypto';
import { choice } from '../../errors.js';

export function generateCode(randomInt = cryptoRandomInt) {
  return String(randomInt(1_000_000_000_000)).padStart(12, '0');
}

export function validatePaymentMethod(value) {
  return choice(value, ['transfer_bank', 'ewallet'], 'Metode pembayaran');
}
