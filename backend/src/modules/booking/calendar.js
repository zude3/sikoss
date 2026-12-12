import { invalid } from '../../errors.js';

export function validDate(value) {
  if (typeof value !== 'string' || !/^[2-9]\d{3}-\d{2}-\d{2}$/.test(value)) return false;
  const date = new Date(value + 'T00:00:00Z');
  return !Number.isNaN(date.valueOf()) && date.toISOString().slice(0, 10) === value;
}

export function today(timeZone, now = new Date()) {
  const parts = Object.fromEntries(new Intl.DateTimeFormat('en', {
    timeZone, year: 'numeric', month: '2-digit', day: '2-digit',
  }).formatToParts(now).map(part => [part.type, part.value]));
  return [parts.year, parts.month, parts.day].join('-');
}

export function addDays(day, delta) {
  const date = new Date(day + 'T00:00:00Z');
  date.setUTCDate(date.getUTCDate() + delta);
  return date.toISOString().slice(0, 10);
}

export function addMonths(day, delta) {
  const [year, month, date] = day.split('-').map(Number);
  const last = new Date(Date.UTC(year, month + delta, 0)).getUTCDate();
  return new Date(Date.UTC(year, month - 1 + delta, Math.min(date, last)))
    .toISOString().slice(0, 10);
}

export function leaseDates(startsOn, months, currentDate) {
  if (!validDate(startsOn) || startsOn < currentDate || startsOn > addMonths(currentDate, 12)) {
    throw invalid('Tanggal mulai harus dalam 12 bulan ke depan.');
  }
  if (!Number.isInteger(months) || months < 1 || months > 12) {
    throw invalid('Durasi sewa harus 1–12 bulan.');
  }
  return { startsOn, endsOn: addMonths(startsOn, months), months };
}

export function availableStartDates(firstDate, lastDate, months, reservations, limit = 3) {
  const dates = [];
  let candidate = firstDate;
  while (candidate <= lastDate && dates.length < limit) {
    const endsOn = addMonths(candidate, months);
    const blocking = reservations.find(row => row.starts_on < endsOn && row.ends_on > candidate);
    if (blocking) {
      candidate = blocking.ends_on;
    } else {
      dates.push({ starts_on: candidate, ends_on: endsOn });
      candidate = addDays(candidate, 1);
    }
  }
  return dates;
}

export function nextBillingPeriods(leaseStart, months, currentDate) {
  const result = [];
  for (let index = 0; index < months; index++) {
    const startsOn = addMonths(leaseStart, index);
    if (index > 0 && startsOn > currentDate) break;
    result.push({ startsOn, endsOn: addMonths(leaseStart, index + 1) });
  }
  return result;
}
