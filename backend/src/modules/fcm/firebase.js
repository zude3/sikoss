import { applicationDefault, getApps, initializeApp } from 'firebase-admin/app';
import { getMessaging } from 'firebase-admin/messaging';

let messaging;

export function getFcmMessaging() {
  if (messaging) return messaging;
  if (!getApps().length) {
    initializeApp({ credential: applicationDefault() });
  }
  messaging = getMessaging();
  return messaging;
}
