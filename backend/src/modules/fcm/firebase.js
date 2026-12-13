import { applicationDefault, cert, getApps, initializeApp } from 'firebase-admin/app';
import { getMessaging } from 'firebase-admin/messaging';

let messaging = null;

export function getFcmMessaging() {
  if (messaging) return messaging;

  if (!getApps().length) {
    const rawJson = process.env.FIREBASE_SERVICE_ACCOUNT_JSON;

    if (rawJson) {
      const serviceAccount = JSON.parse(rawJson);
      initializeApp({
        credential: cert({
          projectId: serviceAccount.project_id,
          clientEmail: serviceAccount.client_email,
          privateKey: serviceAccount.private_key,
        }),
      });
    } else {
      if (!process.env.GOOGLE_APPLICATION_CREDENTIALS) {
        throw new Error(
          'Firebase credentials belum diisi. Gunakan GOOGLE_APPLICATION_CREDENTIALS atau FIREBASE_SERVICE_ACCOUNT_JSON.',
        );
      }
      initializeApp({ credential: applicationDefault() });
    }
  }

  messaging = getMessaging();
  return messaging;
}