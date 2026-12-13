import test from 'node:test';
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';

test('Firebase Admin initializes with ADC configuration and reuses its messaging instance', () => {
  const env = { ...process.env, GOOGLE_CLOUD_PROJECT: 'sikos-fcm-test' };
  delete env.GOOGLE_APPLICATION_CREDENTIALS;
  delete env.FIREBASE_SERVICE_ACCOUNT_JSON;
  delete env.FIREBASE_CONFIG;
  const result = spawnSync(process.execPath, ['--input-type=module', '-e', `
    import assert from 'node:assert/strict';
    import { getApp } from 'firebase-admin/app';
    import { getFcmMessaging } from './src/modules/fcm/firebase.js';
    const messaging = getFcmMessaging();
    assert.equal(typeof messaging.sendEachForMulticast, 'function');
    assert.equal(getFcmMessaging(), messaging);
    assert.equal(getApp().options.projectId, 'sikos-fcm-test');
  `], { cwd: new URL('../', import.meta.url), env, encoding: 'utf8', timeout: 20000 });
  assert.equal(result.status, 0, result.stderr || result.error?.message);
});
