import { SESv2Client, SendEmailCommand } from '@aws-sdk/client-sesv2';

export function mailSender(env = process.env) {
  const to = env.APP_STORE_ALERT_TO?.trim();
  const from = env.APP_STORE_MAIL_FROM?.trim();
  if (!to || !from || !env.APP_STORE_SES_ACCESS_KEY_ID || !env.APP_STORE_SES_SECRET_ACCESS_KEY) throw Error('App Store email configuration missing');
  const client = new SESv2Client({ region: env.APP_STORE_SES_REGION || 'us-east-1', credentials: { accessKeyId: env.APP_STORE_SES_ACCESS_KEY_ID, secretAccessKey: env.APP_STORE_SES_SECRET_ACCESS_KEY } });
  return async ({ subject, text }) => {
    await client.send(new SendEmailCommand({ FromEmailAddress: from, Destination: { ToAddresses: [to] }, Content: { Simple: { Subject: { Data: subject.replace(/[\x00-\x1f\x7f]/g, ' ').slice(0, 200), Charset: 'UTF-8' }, Body: { Text: { Data: text, Charset: 'UTF-8' } } } } }));
    return true;
  };
}
