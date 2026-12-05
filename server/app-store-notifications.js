import { readFileSync } from 'node:fs';
import { DatabaseSync } from 'node:sqlite';
import { Environment, SignedDataVerifier, VerificationStatus } from '@apple/app-store-server-library';
import { alertFor } from './app-store-alerts.js';
import { mailSender } from './app-store-mail.js';

export function appleVerifier(sandbox) {
  const roots = ['AppleIncRootCertificate.cer', 'AppleRootCA-G2.cer', 'AppleRootCA-G3.cer'].map(name => readFileSync(new URL(`./certificates/apple/${name}`, import.meta.url)));
  return new SignedDataVerifier(roots, true, sandbox ? Environment.SANDBOX : Environment.PRODUCTION, 'com.ordinaryrocket.watchworkoutpro', 6822902745);
}

// Separate operator state; never joins purchases to connector accounts or workouts.
export class AlertDelivery {
  constructor(file, send) {
    this.db = new DatabaseSync(file);
    this.db.exec('PRAGMA journal_mode=WAL; CREATE TABLE IF NOT EXISTS alerts (hash TEXT PRIMARY KEY, sent_at INTEGER NOT NULL)');
    this.send = send;
    this.tail = Promise.resolve();
  }
  deliver(alert) {
    const run = this.tail.then(async () => {
      const key = alert.key.toString('hex');
      if (this.db.prepare('SELECT 1 FROM alerts WHERE hash=?').get(key)) return;
      if (!await this.send(alert)) throw Error('Mail not accepted');
      this.db.prepare('INSERT INTO alerts VALUES (?,?)').run(key, Date.now());
      this.db.prepare('DELETE FROM alerts WHERE sent_at < ?').run(Date.now() - 90 * 86400_000);
    });
    this.tail = run.catch(() => {});
    return run;
  }
  close() { this.db.close(); }
}

export function notificationHandler({ verifier, delivery, sandbox }) {
  return async (req, res) => {
    if (typeof req.body?.signedPayload !== 'string' || !req.body.signedPayload || req.body.signedPayload.length > 100_000) return res.sendStatus(400);
    let notification, transaction = null;
    try {
      notification = await verifier.verifyAndDecodeNotification(req.body.signedPayload);
      if (notification.data?.signedTransactionInfo) transaction = await verifier.verifyAndDecodeTransaction(notification.data.signedTransactionInfo);
    } catch (error) {
      const temporary = error.status === undefined || error.status === VerificationStatus.FAILURE || error.status === VerificationStatus.RETRYABLE_VERIFICATION_FAILURE;
      return res.sendStatus(temporary ? 503 : 400);
    }
    const alert = alertFor(notification, transaction, sandbox);
    if (alert) {
      try { await delivery.deliver(alert); }
      catch { console.error('App Store alert delivery failed; Apple must retry'); return res.sendStatus(503); }
    }
    return res.sendStatus(200);
  };
}

export function installAppStoreNotifications(app, { dataDir, env = process.env }) {
  if (!env.APP_STORE_ALERT_TO) return;
  const delivery = new AlertDelivery(`${dataDir}/app-store-alerts.sqlite`, mailSender(env));
  for (const sandbox of [false, true]) {
    app.post(`/api/app-store/notifications/${sandbox ? 'sandbox' : 'production'}`, notificationHandler({ verifier: appleVerifier(sandbox), delivery, sandbox }));
  }
  return delivery;
}
