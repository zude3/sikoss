import { conflict, invalid, text } from '../../errors.js';
import { addDays, validDate } from '../booking/calendar.js';

export function canRequestExtension(status) {
  return ['belum_bayar', 'terlambat', 'ditolak'].includes(status);
}

export function validateExtension(currentDue, requested, reason, status, cfg) {
  if (!canRequestExtension(status)) throw conflict('Status tagihan tidak mengizinkan perpanjangan.');
  if (!validDate(requested) || requested <= currentDue || requested > addDays(currentDue, cfg.extensionMaxDays)) {
    throw invalid('Tanggal baru harus sesudah jatuh tempo dan maksimal ' + cfg.extensionMaxDays + ' hari setelahnya.');
  }
  return text(reason, 'Alasan', 255, 10);
}

export function decideExtension(currentDue, requested, cfg) {
  if (requested <= addDays(currentDue, cfg.extensionApproveDays)) {
    return { status: 'disetujui', note: null };
  }
  return { status: 'ditolak', note: 'Perpanjangan melebihi batas persetujuan otomatis' };
}
