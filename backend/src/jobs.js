import { today } from './modules/booking/calendar.js';
import { decideBooking, dueBookings } from './modules/booking/routes.js';
import { ensureBills, refreshBilling } from './modules/billing/routes.js';
import { refreshFavorites } from './modules/catalog/routes.js';
import { refreshComplaints } from './modules/complaints/routes.js';
import { remindReviews } from './modules/reviews/routes.js';
import { processFcmOutbox } from './modules/fcm/worker.js';

async function runBookingJobs(db, cfg) {
  const current = today(cfg.timeZone);
  const waiting = await dueBookings(db);
  for (const booking of waiting) await decideBooking(db, booking, current, ensureBills);
}

async function runMaintenanceJobs(db, cfg) {
  const current = today(cfg.timeZone);
  await refreshBilling(db, cfg, current);
  await refreshComplaints(db, cfg);
  await refreshFavorites(db, current);
  await remindReviews(db, current);
  await processFcmOutbox(db, cfg);
}

export async function runJobs(db, cfg) {
  await runBookingJobs(db, cfg);
  await runMaintenanceJobs(db, cfg);
}

function scheduleJobs(job, interval) {
  let stopped = false;
  let timer;
  let running = Promise.resolve();
  async function tick() {
    try {
      await job();
    } catch (error) {
      console.error('Simulasi gagal:', error.code ?? error.name);
    } finally {
      if (!stopped) timer = setTimeout(() => { running = tick(); }, interval * 1000);
    }
  }
  running = tick();
  return async () => {
    stopped = true;
    clearTimeout(timer);
    await running;
  };
}

export function startJobs(db, cfg) {
  const stopBooking = scheduleJobs(() => runBookingJobs(db, cfg), cfg.bookingPoll);
  const stopMaintenance = scheduleJobs(() => runMaintenanceJobs(db, cfg), cfg.poll);
  return () => Promise.all([stopBooking(), stopMaintenance()]);
}
