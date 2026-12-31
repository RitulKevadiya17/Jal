'use strict';
// 31 Dec 2026 rules that several routes and the daily jobs share: partner OFF days and who covers
// them, live bulk orders, the platform charge from Gold, and notices with warnings and penalties.
const L = require('./lib');
const core = require('./core');

const code4 = () => String(require('crypto').randomInt(1000, 10000));
const IST = (d) => L.dstr(d);

// ---------------------------------------------------------------- OFF days
async function isOff(t, partnerId, date) {
  const r = await t.one('SELECT how FROM partner_days WHERE partner_id = $1 AND date = $2', [partnerId, date]);
  return r ? r.how : null;
}

// A partner who is OFF (leave or suspension) on `date`: each scheduled stop goes to the nearest other
// approved partner who serves that customer and is ON. The covering partner is paid for it.
// Plans keep their partner; only that day's stops move.
async function coverOffDays(t, date) {
  const off = await t.many(`SELECT pd.partner_id, pd.how, p.business_name FROM partner_days pd JOIN partners p ON p.id = pd.partner_id WHERE pd.date = $1`, [date]);
  let moved = 0, stuck = 0;
  for (const o of off) {
    const stops = await t.many(`SELECT d.*, c.lat, c.lng, c.pincode, c.area, c.floor, c.has_lift FROM deliveries d JOIN customers c ON c.user_id = d.customer_id
      WHERE d.partner_id = $1 AND d.date = $2 AND d.status = 'scheduled' AND d.plan_id IS NOT NULL`, [o.partner_id, date]);
    for (const d of stops) {
      const cands = (await core.matchPartners(t, d)).filter((m) => m.partnerId !== o.partner_id);
      let pick = null;
      for (const m of cands) if (!(await isOff(t, m.partnerId, date))) { pick = m; break; }
      if (!pick) { stuck++; continue; }
      const owner = await t.one(`SELECT id FROM partner_members WHERE partner_id = $1 AND role = 'owner'`, [pick.partnerId]);
      await t.query('UPDATE deliveries SET partner_id = $2, member_id = $3, extra = true WHERE id = $1', [d.id, pick.partnerId, owner.id]);
      moved++;
      const po = await t.one('SELECT owner_id FROM partners WHERE id = $1', [pick.partnerId]);
      await core.notify(t, po.owner_id, 'cover', 'Extra delivery added', `${d.bottles} bottle${d.bottles > 1 ? 's' : ''} on ${L.fmtDate(date)} for a customer of ${o.business_name}. You are paid for it.`, { date });
    }
  }
  if (stuck && core.onAlert) core.onAlert(`${stuck} stop(s) on ${date} have no partner to cover them`);
  return { moved, stuck };
}

// Back ON before the day starts: the stops that went to others come back.
async function takeBack(t, partnerId, date) {
  const owner = await t.one(`SELECT id FROM partner_members WHERE partner_id = $1 AND role = 'owner'`, [partnerId]);
  const r = await t.query(`UPDATE deliveries d SET partner_id = $1, member_id = COALESCE(p.member_id, $3), extra = false FROM plans p
    WHERE p.id = d.plan_id AND p.partner_id = $1 AND d.partner_id <> $1 AND d.date = $2 AND d.status = 'scheduled'`, [partnerId, date, owner.id]);
  return r.rowCount || 0;
}

// ---------------------------------------------------------------- live bulk orders
// Paid (held) live order: the customer's own partner has `live_own_minutes` to accept; with no own
// partner, or after that, it goes to every ON partner within `live_radius_km`, and the first to accept gets it.
async function liveStart(t, bulk) {
  const S = await core.settings();
  if (bulk.partner_id) {
    const own = await t.one('SELECT owner_id FROM partners WHERE id = $1', [bulk.partner_id]);
    const until = new Date(L.clock.now().getTime() + S.live_own_minutes * 60e3);
    await t.query(`UPDATE bulk_orders SET own_until = $2, request_expires_at = $3 WHERE id = $1`, [bulk.id, until, new Date(L.clock.now().getTime() + 3 * 3600e3)]);
    await t.query(`INSERT INTO bulk_offers(bulk_id, partner_id, price) VALUES ($1,$2,$3) ON CONFLICT DO NOTHING`, [bulk.id, bulk.partner_id, bulk.price]);
    await core.notify(t, own.owner_id, 'live_order', `Live order: ${bulk.bottles} bottles now`, `Your customer needs it now. Accept within ${S.live_own_minutes} minutes, or it goes to partners nearby.`, { bulkId: bulk.id });
    return { stage: 'own' };
  }
  await t.query(`UPDATE bulk_orders SET request_expires_at = $2 WHERE id = $1`, [bulk.id, new Date(L.clock.now().getTime() + 3 * 3600e3)]);
  return liveBroadcast(t, bulk);
}

async function liveBroadcast(t, bulk) {
  const S = await core.settings();
  const R = S.live_radius_km * 1000;
  const today = L.today();
  const ps = await t.many(`SELECT p.id, p.owner_id, p.last_lat, p.last_lng, p.last_at,
      (SELECT a.center_lat FROM areas a WHERE a.partner_id = p.id AND a.active AND a.kind = 'circle' ORDER BY a.created_at LIMIT 1) AS alat,
      (SELECT a.center_lng FROM areas a WHERE a.partner_id = p.id AND a.active AND a.kind = 'circle' ORDER BY a.created_at LIMIT 1) AS alng
    FROM partners p WHERE p.status = 'approved' AND (p.suspended_until IS NULL OR p.suspended_until < $1)
      AND NOT EXISTS (SELECT 1 FROM partner_days pd WHERE pd.partner_id = p.id AND pd.date = $1)`, [today]);
  let sent = 0;
  for (const p of ps) {
    const fresh = p.last_at && (L.clock.now() - new Date(p.last_at)) < 30 * 60e3;
    const lat = fresh ? p.last_lat : p.alat, lng = fresh ? p.last_lng : p.alng;
    if (lat == null || L.distanceM(lat, lng, bulk.lat, bulk.lng) > R) continue;
    const ins = await t.one(`INSERT INTO bulk_offers(bulk_id, partner_id, price) VALUES ($1,$2,$3) ON CONFLICT DO NOTHING RETURNING partner_id`, [bulk.id, p.id, bulk.price]);
    if (!ins) continue;
    sent++;
    await core.notify(t, p.owner_id, 'live_order', `Live order nearby: ${bulk.bottles} bottles`, 'First partner to accept gets it. Open JalLink.', { bulkId: bulk.id });
  }
  await t.query(`UPDATE bulk_orders SET status = 'broadcast' WHERE id = $1`, [bulk.id]);
  if (!sent) {
    await core.notify(t, bulk.customer_id, 'live_wait', 'Looking for a partner', 'No partner is free near you right now. We keep trying for 3 hours. If no one takes it, you are not charged.', { bulkId: bulk.id });
  }
  return { stage: 'broadcast', sent };
}

// Runs every minute: own-partner time over → broadcast; 3 hours with no one → money released.
async function liveTick(t) {
  const now = L.clock.now();
  for (const b of await t.many(`SELECT * FROM bulk_orders WHERE live AND status = 'requested' AND own_until IS NOT NULL AND own_until < $1`, [now])) {
    await t.query(`UPDATE bulk_offers SET status = 'gone' WHERE bulk_id = $1 AND status = 'open'`, [b.id]);
    await liveBroadcast(t, b);
  }
  for (const b of await t.many(`SELECT b.* FROM bulk_orders b JOIN payments p ON p.bulk_id = b.id WHERE b.live AND b.status IN ('requested','broadcast') AND p.status = 'held' AND b.request_expires_at < $1`, [now])) {
    await t.query(`UPDATE bulk_orders SET status = 'expired' WHERE id = $1`, [b.id]);
    await t.query(`UPDATE bulk_offers SET status = 'gone' WHERE bulk_id = $1 AND status = 'open'`, [b.id]);
    const p = await t.one('SELECT * FROM payments WHERE bulk_id = $1', [b.id]);
    await core.releasePayment(t, p, 'No partner took the live order');
    await core.notify(t, b.customer_id, 'live_expired', 'No partner was free', 'Your live order was not taken. ' + core.moneyBack(), { bulkId: b.id });
  }
}

async function liveAccept(t, bulkId, partner) {
  const b = await t.one(`SELECT * FROM bulk_orders WHERE id = $1 FOR UPDATE`, [bulkId]);
  if (!b || !b.live || !['requested', 'broadcast'].includes(b.status)) throw L.conflict('gone', 'Another partner already took this order.');
  const offer = await t.one(`SELECT * FROM bulk_offers WHERE bulk_id = $1 AND partner_id = $2 AND status = 'open'`, [b.id, partner.id]);
  if (!offer) throw L.conflict('gone', 'This order is no longer open for you.');
  if (await isOff(t, partner.id, L.today())) throw L.conflict('off', 'You are OFF today. Turn Today ON first.');
  const pay = await t.one('SELECT * FROM payments WHERE bulk_id = $1', [b.id]);
  await core.capturePayment(t, pay);
  const code = code4();
  await t.query(`UPDATE bulk_orders SET status = 'accepted', partner_id = $2, accepted_at = now(), code = $3, date = $4 WHERE id = $1`, [b.id, partner.id, code, L.today()]);
  await t.query(`UPDATE bulk_offers SET status = CASE WHEN partner_id = $2 THEN 'accepted' ELSE 'gone' END WHERE bulk_id = $1 AND status = 'open'`, [b.id, partner.id]);
  await core.useFreeBottles(t, b.customer_id, b.free_used, { bulkId: b.id });
  const owner = await t.one(`SELECT id FROM partner_members WHERE partner_id = $1 AND role = 'owner'`, [partner.id]);
  await t.query(`INSERT INTO deliveries(bulk_id, customer_id, partner_id, member_id, date, slot, bottles, price, code) VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9)`,
    [b.id, b.customer_id, partner.id, owner.id, L.today(), b.slot, b.bottles, b.price, code]);
  await core.notify(t, b.customer_id, 'live_accepted', `${partner.business_name} is coming`, `Share code ${code} with the partner when the bottles arrive.`, { bulkId: b.id }, { sms: true, smsVars: { var1: partner.business_name.slice(0, 30), var2: code } });
  return { ok: true };
}

// ---------------------------------------------------------------- platform charge (Gold and above)
// ₹30 for each day a partner from Gold up delivered at least one bottle; one charge per day.
async function platformCharges(t, date) {
  const S = await core.settings();
  if (!(S.platform_charge_paise > 0)) return 0;
  const r = await t.query(`INSERT INTO wallet_ledger(partner_id, amount, kind, ref, available_at)
    SELECT p.id, $2::int, 'platform_charge', $3::text, now() FROM partners p
    WHERE p.stage NOT IN ('silver') AND EXISTS (SELECT 1 FROM deliveries d WHERE d.partner_id = p.id AND d.date = $1::date AND d.status = 'delivered')
    ON CONFLICT (partner_id, ref) WHERE kind = 'platform_charge' DO NOTHING`, [date, -S.platform_charge_paise, date]);
  return r.rowCount || 0;
}

// ---------------------------------------------------------------- notices
async function raiseNotice(t, { partnerId, deliveryId = null, customerId = null, kind, details }) {
  const S = await core.settings();
  const by = new Date(L.clock.now().getTime() + S.explain_hours * 3600e3);
  const n = await t.one(`INSERT INTO notices(partner_id, delivery_id, customer_id, kind, details, explain_by) VALUES ($1,$2,$3,$4,$5,$6) RETURNING *`,
    [partnerId, deliveryId, customerId, kind, details || null, by]);
  const p = await t.one('SELECT owner_id FROM partners WHERE id = $1', [partnerId]);
  await core.notify(t, p.owner_id, 'notice', 'Notice: please explain', `${noticeLabel(kind)}. Explain within ${S.explain_hours} hours in Account → Records → Notices.`, { noticeId: n.id }, { sms: true, smsVars: { var1: String(S.explain_hours) } });
  return n;
}
const noticeLabel = (k) => ({ not_received: 'A customer said the bottle was not received', gps_away: 'A delivery was confirmed away from the customer', no_delivery: 'A delivery was not made', complaint: 'A customer complaint' }[k] || 'A notice');

// Admin decides with proof. The first proven incident in the warning window is a warning; later
// ones cost the penalty. Two penalties in one calendar month: 2 days suspended, customers covered.
async function decideNotice(t, notice, decision) {
  const S = await core.settings();
  const now = L.clock.now();
  const p = await t.one('SELECT id, owner_id, business_name FROM partners WHERE id = $1', [notice.partner_id]);
  if (decision === 'dismiss') {
    await t.query(`UPDATE notices SET status = 'dismissed', decided_at = $2 WHERE id = $1`, [notice.id, now]);
    await core.notify(t, p.owner_id, 'notice_done', 'Notice closed', 'No action. Thank you for explaining.', { noticeId: notice.id });
    return { status: 'dismissed' };
  }
  const prior = await t.one(`SELECT count(*)::int AS n FROM notices WHERE partner_id = $1 AND id <> $2 AND status IN ('warning','penalty') AND decided_at > $4::timestamptz - make_interval(days => $3)`,
    [p.id, notice.id, S.penalty_window_days, now]);
  if (!prior.n) {
    await t.query(`UPDATE notices SET status = 'warning', decided_at = $2 WHERE id = $1`, [notice.id, now]);
    await core.notify(t, p.owner_id, 'notice_warning', 'Warning', `${noticeLabel(notice.kind)}. This is a warning. The next one within ${Math.round(S.penalty_window_days / 30)} months costs ${L.rupee(S.penalty_paise)}.`, { noticeId: notice.id });
    return { status: 'warning' };
  }
  await t.query(`UPDATE notices SET status = 'penalty', amount = $2, decided_at = $3 WHERE id = $1`, [notice.id, S.penalty_paise, now]);
  await t.query(`INSERT INTO wallet_ledger(partner_id, amount, kind, ref, available_at, created_at) VALUES ($1,$2,'penalty',$3,$4,$4)`, [p.id, -S.penalty_paise, notice.id, now]);
  await core.notify(t, p.owner_id, 'notice_penalty', `Penalty ${L.rupee(S.penalty_paise)}`, `${noticeLabel(notice.kind)}. The amount is taken from your wallet.`, { noticeId: notice.id }, { sms: true, smsVars: { var1: L.rupee(S.penalty_paise) } });
  const month = L.today().slice(0, 7);
  const inMonth = await t.one(`SELECT count(*)::int AS n FROM notices WHERE partner_id = $1 AND status = 'penalty' AND to_char(decided_at AT TIME ZONE 'Asia/Kolkata', 'YYYY-MM') = $2`, [p.id, month]);
  let suspended = null;
  if (inMonth.n >= 2) {
    const d1 = L.addDays(L.today(), 1), d2 = L.addDays(L.today(), 2);
    for (const d of [d1, d2]) await t.query(`INSERT INTO partner_days(partner_id, date, how) VALUES ($1,$2,'suspended') ON CONFLICT (partner_id, date) DO UPDATE SET how = 'suspended'`, [p.id, d]);
    await t.query('UPDATE partners SET suspended_until = $2 WHERE id = $1', [p.id, d2]);
    for (const d of [d1, d2]) await coverOffDays(t, d);
    await core.notify(t, p.owner_id, 'suspended', 'Suspended for 2 days', `Two penalties this month. Your customers are served by nearby partners on ${L.fmtDate(d1)} and ${L.fmtDate(d2)} and come back to you after.`, {}, { sms: true, smsVars: { var1: L.fmtDate(d1), var2: L.fmtDate(d2) } });
    suspended = { from: d1, to: d2 };
  }
  return { status: 'penalty', suspended };
}

// ---------------------------------------------------------------- payments
// Money held (app confirm or Razorpay webhook, whichever comes first). Renewals start at once;
// new plans and bulk orders go to the partner; live orders start their 10 minutes.
async function paymentHeld(t, p, gatewayPaymentId) {
  await t.query(`UPDATE payments SET status = 'held', gateway_payment = $2 WHERE id = $1 AND status = 'created'`, [p.id, gatewayPaymentId]);
  if (p.plan_id) {
    const plan = await t.one('SELECT * FROM plans WHERE id = $1', [p.plan_id]);
    if (plan.renewal_of) {
      const r = await core.activatePlan(t, plan, null);
      return { status: 'active', renewal: true, ...r };
    }
    const owner = await t.one('SELECT owner_id FROM partners WHERE id = $1', [plan.partner_id]);
    const c = await t.one('SELECT name FROM users WHERE id = $1', [p.customer_id]);
    await core.notify(t, owner.owner_id, 'new_request', 'New customer request', `${c.name || 'A customer'} wants ${plan.bottles} bottles. Answer by ${L.fmtTime(plan.request_expires_at)}.`, { planId: plan.id },
      { sms: true, smsVars: { var1: String(plan.bottles), var2: L.fmtTime(plan.request_expires_at) } });
    return { status: 'waiting', expiresAt: plan.request_expires_at };
  }
  const bulk = await t.one('SELECT * FROM bulk_orders WHERE id = $1', [p.bulk_id]);
  if (bulk.live) { const r = await liveStart(t, bulk); return { status: 'waiting', live: r.stage }; }
  const owner = await t.one('SELECT owner_id FROM partners WHERE id = $1', [bulk.partner_id]);
  await core.notify(t, owner.owner_id, 'bulk_request', 'Bulk order request', `${bulk.bottles} bottles on ${L.fmtDate(L.dstr(bulk.date))}. Answer by ${L.fmtTime(bulk.request_expires_at)}.`, { bulkId: bulk.id });
  return { status: 'waiting' };
}

module.exports = { paymentHeld, isOff, coverOffDays, takeBack, liveStart, liveBroadcast, liveTick, liveAccept, platformCharges, raiseNotice, decideNotice, noticeLabel, code4, IST };
