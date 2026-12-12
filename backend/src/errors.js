export class ApiError extends Error {
  constructor(status, code, message) {
    super(message);
    this.status = status;
    this.code = code;
  }
}

export function invalid(message) {
  return new ApiError(422, 'VALIDATION_ERROR', message);
}

export function missing(message = 'Data tidak ditemukan.') {
  return new ApiError(404, 'NOT_FOUND', message);
}

export function conflict(message) {
  return new ApiError(409, 'CONFLICT', message);
}

export function text(value, label, max, min = 1) {
  const clean = typeof value === 'string' ? value.trim() : '';
  if (clean.length < min || clean.length > max) {
    throw invalid(label + ' harus berisi ' + min + '–' + max + ' karakter.');
  }
  return clean;
}

export function number(value, label, min, max, whole = true) {
  if ((typeof value !== 'string' && typeof value !== 'number') || String(value).trim() === '') {
    throw invalid(label + ' wajib diisi.');
  }
  const result = Number(value);
  if (!Number.isFinite(result) || (whole && !Number.isInteger(result)) || result < min || result > max) {
    throw invalid(label + ' tidak valid.');
  }
  return result;
}

export function id(value) {
  return number(value, 'ID', 1, 4294967295);
}

export function choice(value, choices, label) {
  if (!choices.includes(value)) throw invalid(label + ' tidak valid.');
  return value;
}
