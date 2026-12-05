import test from 'node:test';
import assert from 'node:assert/strict';
import express from 'express';
import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { VerificationStatus } from '@apple/app-store-server-library';
import { alertFor } from '../app-store-alerts.js';
import { AlertDelivery, notificationHandler, appleVerifier } from '../app-store-notifications.js';

const n = (notificationType = 'SUBSCRIBED', extra = {}) => ({ notificationUUID: 'test-uuid', signedDate: Date.now(), notificationType, ...extra });
const t = (extra = {}) => ({ transactionId: 'transaction', productId: 'com.ordinaryrocket.watchworkoutpro.pro.monthly', inAppOwnershipType: 'PURCHASED', price: 1990, currency: 'USD', ...extra });

test('alerts identify plans, actual customer price, free offers and lifecycle events', () => {
  const alert = alertFor(n(), t(), false);
  assert.match(alert.subject, /^Watch Workout Pro: Subscription started/);
  assert.match(alert.text, /\$1.99/);
  assert.match(alertFor(n('ONE_TIME_CHARGE'), t({ productId: 'com.ordinaryrocket.watchworkoutpro.pro.lifetime', price: 0 }), false).subject, /Free Lifetime activation/);
  for (const kind of ['DID_RENEW', 'REFUND', 'DID_FAIL_TO_RENEW', 'EXPIRED']) assert.ok(alertFor(n(kind), t(), false));
  assert.ok(alertFor(n('DID_CHANGE_RENEWAL_STATUS', { subtype: 'AUTO_RENEW_DISABLED' }), t(), false));
  assert.equal(alertFor(n('DID_CHANGE_RENEWAL_STATUS', { subtype: 'AUTO_RENEW_ENABLED' }), t(), false), null);
});
test('sandbox sales, unknown products, family sharing and old/future events are ignored', () => {
  assert.equal(alertFor(n(), t(), true), null);
  assert.equal(alertFor(n(), t({ productId: 'other-app' }), false), null);
  assert.equal(alertFor(n(), t({ inAppOwnershipType: 'FAMILY_SHARED' }), false), null);
  assert.equal(alertFor(n('SUBSCRIBED', { signedDate: Date.now() - 31 * 86400_000 }), t(), false), null);
  assert.equal(alertFor(n('SUBSCRIBED', { signedDate: Date.now() + 600_000 }), t(), false), null);
  assert.match(alertFor(n('TEST'), null, true).subject, /SANDBOX/);
  assert.ok(appleVerifier(false)); assert.ok(appleVerifier(true));
});
test('concurrent retries send once, persist across restart and failed sends retry', async () => {
  const dir = mkdtempSync(join(tmpdir(), 'wwp-alerts-'));
  const file = join(dir, 'alerts.sqlite'); let sent = 0, fail = true;
  const send = async () => { if (fail) throw Error('SES unavailable'); sent++; return true; };
  let d = new AlertDelivery(file, send);
  try {
    const alert = alertFor(n(), t(), false);
    await assert.rejects(d.deliver(alert)); fail = false;
    await Promise.all([d.deliver(alert), d.deliver(alert)]); assert.equal(sent, 1);
    d.close(); d = new AlertDelivery(file, send);
    await d.deliver(alert); assert.equal(sent, 1);
    await d.deliver(alertFor(n('REFUND'), t(), false)); assert.equal(sent, 2);
  } finally { d.close(); rmSync(dir, { recursive: true }); }
});
test('HTTP rejects invalid signatures, verifies nested transaction, retries temporary failures', async context => {
  const app = express(); app.use(express.json()); let mode = 'ok', delivered = 0, nested = 0;
  const verifier = {
    async verifyAndDecodeNotification() {
      if (mode === 'invalid') throw { status: VerificationStatus.INVALID_APP_IDENTIFIER };
      if (mode === 'offline') throw { status: VerificationStatus.RETRYABLE_VERIFICATION_FAILURE };
      return n('SUBSCRIBED', { data: { signedTransactionInfo: 'signed-transaction' } });
    },
    async verifyAndDecodeTransaction() { nested++; if (mode === 'bad-inner') throw {status: VerificationStatus.VERIFICATION_FAILURE}; return t(); }
  };
  app.post('/', notificationHandler({ verifier, delivery: { async deliver() { if (mode === 'mail-fail') throw Error(); delivered++; } }, sandbox: false }));
  const server = app.listen(0); context.after(() => server.close());
  const url = `http://127.0.0.1:${server.address().port}`;
  const post = body => fetch(url, { method: 'POST', headers: {'Content-Type':'application/json'}, body: JSON.stringify(body) });
  assert.equal((await post({})).status, 400);
  mode='invalid'; assert.equal((await post({signedPayload:'bad'})).status,400);
  mode='offline'; assert.equal((await post({signedPayload:'test'})).status,503);
  mode='bad-inner'; assert.equal((await post({signedPayload:'test'})).status,400); assert.equal(delivered,0);
  mode='mail-fail'; assert.equal((await post({signedPayload:'test'})).status,503);
  mode='ok'; assert.equal((await post({signedPayload:'test'})).status,200); assert.equal(delivered,1); assert.equal(nested,3);
});
