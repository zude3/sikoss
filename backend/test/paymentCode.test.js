import assert from 'node:assert/strict';
import test from 'node:test';
import { generateCode, validatePaymentMethod } from '../src/modules/billing/paymentCode.js';

test('kode pembayaran selalu 12 digit termasuk angka nol di depan', () => {
  assert.equal(generateCode(() => 42), '000000000042');
  assert.equal(generateCode(max => max - 1), '999999999999');
  assert.match(generateCode(), /^\d{12}$/);
});

test('metode pembayaran dibatasi pada metode simulasi yang dikenal', () => {
  assert.equal(validatePaymentMethod('transfer_bank'), 'transfer_bank');
  assert.equal(validatePaymentMethod('ewallet'), 'ewallet');
  assert.throws(() => validatePaymentMethod('tunai'), { status: 422 });
});
