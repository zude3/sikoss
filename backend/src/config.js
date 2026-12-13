function integer(name, fallback, minimum, maximum) {
  const value = Number(process.env[name] || fallback);
  if (!Number.isInteger(value) || value < minimum || value > maximum) {
    throw new Error(name + ' tidak valid.');
  }
  return value;
}

export function config() {
  const timeZone = process.env.APP_TIME_ZONE || 'Asia/Jakarta';
  new Intl.DateTimeFormat('en', { timeZone });
  const simulationUsers = (process.env.SIMULASI_USER_IDS || '').split(',').map(value => value.trim()).filter(Boolean);
  if (simulationUsers.some(value => !/^\d+$/.test(value) || Number(value) < 1 || Number(value) > 4294967295)) {
    throw new Error('SIMULASI_USER_IDS harus berisi ID penyewa yang dipisahkan koma.');
  }
  const androidLinkFingerprints = (process.env.SIKOS_LINK_CERT_SHA256 || '')
    .split(',').map(value => value.trim().toUpperCase()).filter(Boolean);
  if (androidLinkFingerprints.some(value => !/^(?:[0-9A-F]{2}:){31}[0-9A-F]{2}$/.test(value))) {
    throw new Error('SIKOS_LINK_CERT_SHA256 tidak valid.');
  }
  if (!['true', 'false'].includes((process.env.FCM_ENABLED || 'true').toLowerCase())) {
    throw new Error('FCM_ENABLED harus true atau false.');
  }
  return {
    host: process.env.HOST || '127.0.0.1',
    port: integer('PORT', 3000, 1, 65535),
    timeZone,
    androidLinkFingerprints: [...new Set(androidLinkFingerprints)],
    delay: integer('SIM_DELAY_SECONDS', 30, 1, 3600),
    poll: integer('SIM_POLL_SECONDS', 10, 1, 60),
    bookingDelay: integer('BOOKING_DECISION_DELAY_SECONDS', 10, 1, 3600),
    bookingPoll: integer('BOOKING_POLL_SECONDS', 2, 1, 60),
    lateFeePercentPerDay: integer('LATE_FEE_PERCENT_PER_DAY', 1, 0, 100),
    lateFeeMaxPercent: integer('LATE_FEE_MAX_PERCENT', 10, 0, 100),
    extensionMaxDays: integer('EXTENSION_MAX_DAYS', 14, 1, 60),
    extensionApproveDays: integer('EXTENSION_APPROVE_DAYS', 7, 1, 60),
    paymentCodeTtlMinutes: integer('PAYMENT_CODE_TTL_MINUTES', 1440, 1, 10080),
    billingSimulationUsers: [...new Set(simulationUsers.map(Number))],
    demo: process.env.DEMO_DATA === 'true',
    fcmEnabled: (process.env.FCM_ENABLED || 'true').toLowerCase() === 'true',
  };
}
