import assert from 'node:assert/strict';
import test from 'node:test';
import { decideExtension, validateExtension } from '../src/modules/billing/extension.js';

const cfg = { extensionMaxDays: 14, extensionApproveDays: 7 };
const due = '2026-12-25';
const reason = 'Menunggu gaji bulanan';

test('pengajuan menerima batas maksimum dan merapikan alasan', () => {
  assert.equal(validateExtension(due, '2027-01-08', ' ' + reason, 'ditolak', cfg), reason);
  assert.throws(() => validateExtension(due, '2027-01-09', reason, 'belum_bayar', cfg), /maksimal 14 hari/);
  assert.throws(() => validateExtension(due, due, reason, 'belum_bayar', cfg), /sesudah jatuh tempo/);
});

test('pengajuan menolak alasan singkat dan status yang terkunci', () => {
  assert.throws(() => validateExtension(due, '2026-12-26', 'Gaji', 'terlambat', cfg), /Alasan/);
  assert.throws(() => validateExtension(due, '2026-12-26', reason, 'menunggu_verifikasi', cfg), { status: 409 });
});

test('simulator menyetujui batas tepat dan menolak hari berikutnya', () => {
  assert.deepEqual(decideExtension(due, '2027-01-01', cfg), { status: 'disetujui', note: null });
  assert.deepEqual(decideExtension(due, '2027-01-02', cfg), {
    status: 'ditolak', note: 'Perpanjangan melebihi batas persetujuan otomatis',
  });
});
