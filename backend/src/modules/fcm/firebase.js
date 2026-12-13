import { cert, getApps, initializeApp } from 'firebase-admin/app';

export function getFcmMessaging() {
  if (messaging) return messaging;

  if (!getApps().length) {
    const rawJson = process.env.FIREBASE_SERVICE_ACCOUNT_JSON;

    if (!rawJson) {
      throw new Error('FIREBASE_SERVICE_ACCOUNT_JSON belum diisi.');
    }

    const serviceAccount = JSON.parse(rawJson);

    initializeApp({
      credential: cert({
        projectId: serviceAccount.project_id,
        clientEmail: serviceAccount.client_email,
        privateKey: serviceAccount.private_key,
      }),
    });
  }

  messaging = getMessaging();
  return messaging;
}