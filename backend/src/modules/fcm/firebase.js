import { applicationDefault, cert, getApps, initializeApp } from 'firebase-admin/app';
import { getMessaging } from 'firebase-admin/messaging';

let messaging = null;

export function getFcmMessaging() {
  if (messaging) return messaging;

  if (!getApps().length) {
    const rawJson = process.env.FIREBASE_SERVICE_ACCOUNT_JSON;

    const serviceAccount = rawJson ? JSON.parse(rawJson) : null;
    const projectId = serviceAccount?.project_id || process.env.GOOGLE_CLOUD_PROJECT || process.env.GCLOUD_PROJECT;
    initializeApp({
      ...(projectId ? { projectId } : {}),
      credential: serviceAccount ? cert({
        projectId: serviceAccount.project_id,
        clientEmail: serviceAccount.client_email,
        privateKey: serviceAccount.private_key,
      }) : applicationDefault(),
    });
  }

  messaging = getMessaging();
  return messaging;
}
