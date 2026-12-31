'use strict';
// SMS through MSG91. Without MSG91_AUTH_KEY it runs in test mode: the login code is TEST_OTP (1234)
// and messages are only logged. India needs DLT-approved templates for every SMS.
//   MSG91_AUTH_KEY, MSG91_OTP_TEMPLATE (OTP template id), and one flow id per SMS kind (TEMPLATE_ENV below)
const KEY = process.env.MSG91_AUTH_KEY;
const live = () => !!KEY;
const TEST_OTP = process.env.TEST_OTP || '1234';

async function sendOtp(phone, code) {
  if (!live()) return { sent: false, test: true };
  const mobile = phone.replace('+', '');
  const r = await fetch(`https://control.msg91.com/api/v5/otp?template_id=${encodeURIComponent(process.env.MSG91_OTP_TEMPLATE || '')}&mobile=${mobile}&otp=${code}`,
    { method: 'POST', headers: { authkey: KEY, 'content-type': 'application/json' }, body: '{}', signal: AbortSignal.timeout(8000) });
  const j = await r.json().catch(() => ({}));
  if (j.type !== 'success') throw new Error('msg91 otp: ' + (j.message || r.status));
  return { sent: true };
}

// Transactional message through a MSG91 flow template with variables var1..varN.
async function sendFlow(phone, templateId, vars) {
  if (!live() || !templateId) { console.log('[sms test]', phone, templateId || '(no template)', JSON.stringify(vars)); return { sent: false }; }
  const r = await fetch('https://control.msg91.com/api/v5/flow/', {
    method: 'POST', headers: { authkey: KEY, 'content-type': 'application/json' },
    body: JSON.stringify({ template_id: templateId, short_url: '0', recipients: [{ mobiles: phone.replace('+', ''), ...vars }] }),
    signal: AbortSignal.timeout(8000),
  });
  const j = await r.json().catch(() => ({}));
  if (j.type !== 'success') throw new Error('msg91 flow: ' + (j.message || r.status));
  return { sent: true };
}
// MSG91 flow id for each kind of SMS, from the server's environment. A kind without one is not sent
// by SMS (the push notification and the in-app message still go out).
// Agreed 31 Dec 2026: SMS only for the login code (sendOtp), partner accepted, the live-order code,
// and partner notices, penalties and suspension. Everything else is a free push notification.
const TEMPLATE_ENV = {
  accepted: 'MSG91_ACCEPTED_TEMPLATE', live_accepted: 'MSG91_LIVE_TEMPLATE',
  notice: 'MSG91_NOTICE_TEMPLATE', notice_penalty: 'MSG91_PENALTY_TEMPLATE', suspended: 'MSG91_SUSPENDED_TEMPLATE',
};
const templateEnv = (kind) => TEMPLATE_ENV[kind] || '';
module.exports = { live, sendOtp, sendFlow, templateEnv, TEMPLATE_ENV, TEST_OTP };
