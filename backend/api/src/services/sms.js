'use strict';
// SMS through MSG91. Without MSG91_AUTH_KEY it runs in test mode: the login code is TEST_OTP (1234)
// and messages are only logged. India needs DLT-approved templates for every SMS.
//   MSG91_AUTH_KEY, MSG91_OTP_TEMPLATE (OTP template id), MSG91_DELIVERY_TEMPLATE (flow template id)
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
module.exports = { live, sendOtp, sendFlow, TEST_OTP };
