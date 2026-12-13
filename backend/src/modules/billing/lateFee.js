export function lateDays(dueOn, asOf) {
  // Tengah malam UTC menjaga selisih hari bebas dari zona waktu perangkat.
  const due = Date.parse(dueOn + 'T00:00:00Z');
  const date = Date.parse(asOf + 'T00:00:00Z');
  return Math.max(0, (date - due) / 86_400_000);
}

export function lateFee(amount, dueOn, asOf, cfg) {
  const late_days = lateDays(dueOn, asOf);
  // Denda dihitung dari tagihan pokok dan dibulatkan ke bawah dalam rupiah.
  const daily = Math.floor(amount * cfg.lateFeePercentPerDay * late_days / 100);
  const maximum = Math.floor(amount * cfg.lateFeeMaxPercent / 100);
  const late_fee = Math.min(daily, maximum);
  return { late_days, late_fee, total_due: amount + late_fee };
}
