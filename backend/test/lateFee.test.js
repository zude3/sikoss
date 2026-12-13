import assert from 'node:assert/strict';
import test from 'node:test';
import { lateDays, lateFee } from '../src/modules/billing/lateFee.js';

const cfg = { lateFeePercentPerDay: 1, lateFeeMaxPercent: 10 };

test('denda nol sebelum dan tepat pada hari jatuh tempo', () => {
  for (const date of ['2026-12-01', '2026-12-02']) {
    assert.deepEqual(lateFee(100_000, '2026-12-02', date, cfg), {
      late_days: 0, late_fee: 0, total_due: 100_000,
    });
  }
});

test('denda sehari dibulatkan ke bawah', () => {
  assert.deepEqual(lateFee(12_345, '2026-12-02', '2026-12-03', cfg), {
    late_days: 1, late_fee: 123, total_due: 12_468,
  });
});

test('denda dibatasi persentase maksimum tanpa mengurangi jumlah hari', () => {
  assert.deepEqual(lateFee(100_000, '2026-12-02', '2026-12-22', cfg), {
    late_days: 20, late_fee: 10_000, total_due: 110_000,
  });
});

test('selisih hari tepat saat berganti bulan dan tahun kabisat', () => {
  assert.equal(lateDays('2028-02-28', '2028-03-01'), 2);
});
