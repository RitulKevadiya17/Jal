'use strict';
// Razorpay webhooks (Dashboard → Webhooks → https://jallink.com/webhooks/razorpay, with a secret in
// RAZORPAY_WEBHOOK_SECRET). Events: payment.authorized, payment.failed, payout.processed,
// payout.reversed, payout.failed, payout.rejected. Each is safe to receive more than once.
const L = require('../lib');
const pay = require('../services/payments');
const ops = require('../ops');

module.exports = ({ db, route, core }) => {
  route('POST', '/webhooks/razorpay', 'public', async ({ body, raw, headers }) => {
    if (!pay.verifyWebhook(raw, headers['x-razorpay-signature'])) throw new L.HttpError(400, 'signature', 'Bad signature');
    const ev = String(body.event || '');
    const ent = (k) => (body.payload && body.payload[k] && body.payload[k].entity) || {};

    if (ev === 'payment.authorized') {
      const pm = ent('payment');
      return db.tx(async (t) => {
        const p = await t.one(`SELECT * FROM payments WHERE gateway = 'razorpay' AND gateway_order = $1 FOR UPDATE`, [pm.order_id]);
        if (!p || p.status !== 'created') return { ok: true, skipped: true };
        if (Number(pm.amount) !== p.amount || pm.currency !== 'INR') {
          if (core.onAlert) core.onAlert(`Razorpay amount mismatch on payment ${p.id}`);
          return { ok: true, mismatch: true };
        }
        await ops.paymentHeld(t, p, pm.id);
        return { ok: true };
      });
    }
    if (ev === 'payment.failed') {
      const pm = ent('payment');
      console.warn('razorpay payment failed', pm.order_id, pm.error_code || '', (pm.error_description || '').slice(0, 120));
      return { ok: true };
    }
    if (ev.startsWith('payout.')) {
      const po = ent('payout');
      const id = po.reference_id;
      if (!/^[0-9a-f-]{36}$/i.test(String(id || ''))) return { ok: true, skipped: true };
      return db.tx(async (t) => {
        const w = await t.one(`SELECT * FROM withdrawals WHERE id = $1 FOR UPDATE`, [id]);
        if (!w || w.status !== 'requested') return { ok: true, skipped: true };
        const owner = await t.one('SELECT owner_id FROM partners WHERE id = $1', [w.partner_id]);
        if (ev === 'payout.processed') {
          await t.query(`UPDATE withdrawals SET status = 'sent', utr = $2, gateway_ref = $3, sent_at = now() WHERE id = $1`, [w.id, po.utr || null, po.id]);
          await core.notify(t, owner.owner_id, 'withdrawal', `${L.rupee(w.amount)} sent to your bank`, po.utr ? `Reference ${po.utr}.` : 'It should show in your bank shortly.', {});
        } else if (['payout.reversed', 'payout.failed', 'payout.rejected'].includes(ev)) {
          await t.query(`UPDATE withdrawals SET status = 'failed', note = $2, gateway_ref = $3 WHERE id = $1`, [w.id, String(po.failure_reason || ev).slice(0, 200), po.id]);
          await t.query(`INSERT INTO wallet_ledger(partner_id, amount, kind, ref, available_at) VALUES ($1,$2,'withdrawal_return',$3, now())`, [w.partner_id, w.amount, w.id]);
          await core.notify(t, owner.owner_id, 'withdrawal', 'Withdrawal could not be sent', 'The money is back in your wallet. Check your bank details.', {});
        }
        return { ok: true };
      });
    }
    return { ok: true, ignored: ev };
  });
};
