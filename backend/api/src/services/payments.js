'use strict';
// Customer payments through Razorpay with "capture later": money is authorised (held) when the customer
// asks for a plan, captured when the partner accepts, and released if not.
//   RAZORPAY_KEY_ID, RAZORPAY_KEY_SECRET. Without them: test mode (the app shows a test "Pay" step).
const crypto = require('crypto');
const ID = process.env.RAZORPAY_KEY_ID, SECRET = process.env.RAZORPAY_KEY_SECRET;
const live = () => !!(ID && SECRET);
const auth = () => 'Basic ' + Buffer.from(`${ID}:${SECRET}`).toString('base64');

async function call(method, path, body) {
  const r = await fetch('https://api.razorpay.com/v1' + path, {
    method, headers: { authorization: auth(), 'content-type': 'application/json' }, body: body ? JSON.stringify(body) : undefined, signal: AbortSignal.timeout(10000),
  });
  const j = await r.json().catch(() => ({}));
  if (!r.ok) throw new Error('razorpay: ' + (j.error && j.error.description || r.status));
  return j;
}
async function createOrder(paymentId, amount) {
  if (!live()) return { gateway: 'test', order: 'test_' + paymentId };
  const o = await call('POST', '/orders', { amount, currency: 'INR', receipt: paymentId, payment_capture: 0, notes: { payment_id: paymentId } });
  return { gateway: 'razorpay', order: o.id, keyId: ID };
}
function verifySignature(order, paymentId, signature) {
  if (!live()) return true;
  const expect = crypto.createHmac('sha256', SECRET).update(`${order}|${paymentId}`).digest('hex');
  return signature && expect.length === signature.length && crypto.timingSafeEqual(Buffer.from(expect), Buffer.from(signature));
}
async function capture(gatewayPayment, amount) {
  if (!live() || !gatewayPayment || gatewayPayment.startsWith('test_')) return { ok: true };
  await call('POST', `/payments/${gatewayPayment}/capture`, { amount, currency: 'INR' });
  return { ok: true };
}
// An authorised payment that is never captured is returned to the customer by Razorpay automatically.
async function release(gatewayPayment) {
  if (!live() || !gatewayPayment || gatewayPayment.startsWith('test_')) return { ok: true };
  return { ok: true, note: 'authorisation lapses and Razorpay returns it' };
}
module.exports = { live, createOrder, verifySignature, capture, release, keyId: () => ID };
