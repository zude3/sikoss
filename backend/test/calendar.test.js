import test from 'node:test';
import assert from 'node:assert/strict';
import { addMonths, availableStartDates, leaseDates, nextBillingPeriods, validDate } from '../src/modules/booking/calendar.js';

test('monthly leases preserve the original day across short months', () => {
  assert.equal(addMonths('2028-01-31', 1), '2028-02-29');
  assert.equal(addMonths('2028-01-31', 2), '2028-03-31');
  assert.deepEqual(leaseDates('2028-01-31', 2, '2028-01-01'), {
    startsOn: '2028-01-31',
    endsOn: '2028-03-31',
    months: 2,
  });
});

test('booking rejects impossible dates, past dates and unsupported durations', () => {
  assert.equal(validDate('2026-02-31'), false);
  assert.throws(() => leaseDates('2026-02-10', 1, '2026-02-11'));
  assert.throws(() => leaseDates('2026-02-10', 0, '2026-02-01'));
  assert.throws(() => leaseDates('2026-02-10', 1.5, '2026-02-01'));
});

test('billing creates the first period on approval and later periods as they begin', () => {
  assert.deepEqual(nextBillingPeriods('2028-01-31', 3, '2028-01-01'), [
    { startsOn: '2028-01-31', endsOn: '2028-02-29' },
  ]);
  assert.deepEqual(nextBillingPeriods('2028-01-31', 3, '2028-03-01'), [
    { startsOn: '2028-01-31', endsOn: '2028-02-29' },
    { startsOn: '2028-02-29', endsOn: '2028-03-31' },
  ]);
});

test('availability suggestions check the full lease and allow booking on checkout day', () => {
  const reservations = [
    { starts_on: '2028-01-01', ends_on: '2028-01-31' },
    { starts_on: '2028-02-10', ends_on: '2028-02-29' },
  ];
  assert.deepEqual(availableStartDates('2028-01-02', '2028-03-01', 1, reservations), [
    { starts_on: '2028-02-29', ends_on: '2028-03-29' },
    { starts_on: '2028-03-01', ends_on: '2028-04-01' },
  ]);
  assert.deepEqual(availableStartDates('2028-01-02', '2028-02-28', 1, reservations), []);
});
