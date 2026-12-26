'use strict';
// Partner withdrawals through RazorpayX Payouts.
//   RAZORPAYX_KEY_ID, RAZORPAYX_KEY_SECRET (or the Razorpay keys), RAZORPAYX_ACCOUNT (your RazorpayX account number).
// Without them: an admin marks each withdrawal "sent" with the bank's UTR.
const ID = process.env.RAZORPAYX_KEY_ID || process.env.RAZORPAY_KEY_ID;
const SECRET = process.env.RAZORPAYX_KEY_SECRET || process.env.RAZORPAY_KEY_SECRET;
const ACCOUNT = process.env.RAZORPAYX_ACCOUNT;
const live = () => !!(ID && SECRET && ACCOUNT);
const auth = () => 'Basic ' + Buffer.from(`${ID}:${SECRET}`).toString('base64');
async function call(method, path, body, idem) {
  const h = { authorization: auth(), 'content-type': 'application/json' };
  if (idem) h['X-Payout-Idempotency'] = idem;
  const r = await fetch('https://api.razorpay.com/v1' + path, { method, headers: h, body: JSON.stringify(body), signal: AbortSignal.timeout(10000) });
  const j = await r.json().catch(() => ({}));
  if (!r.ok) throw new Error('razorpayx: ' + (j.error && j.error.description || r.status));
  return j;
}
// Creates the contact + bank account once; returns its fund account id.
async function fundAccount({ name, phone, account, ifsc, partnerCode }) {
  if (!live()) return 'test_fa_' + partnerCode;
  const c = await call('POST', '/contacts', { name, contact: phone.replace('+91', ''), type: 'vendor', reference_id: partnerCode });
  const fa = await call('POST', '/fund_accounts', { contact_id: c.id, account_type: 'bank_account', bank_account: { name, ifsc, account_number: account } });
  return fa.id;
}
async function pay(fundAccountId, amount, withdrawalId) {
  if (!live()) return { status: 'requested' };
  const p = await call('POST', '/payouts', { account_number: ACCOUNT, fund_account_id: fundAccountId, amount, currency: 'INR', mode: 'IMPS', purpose: 'payout', queue_if_low_balance: true, reference_id: withdrawalId }, withdrawalId);
  return { status: p.status === 'processed' ? 'sent' : 'requested', ref: p.id, utr: p.utr };
}
module.exports = { live, fundAccount, pay };
