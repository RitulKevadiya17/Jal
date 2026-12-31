'use strict';
// Database operations shared by the app, admin and scheduled jobs.
const L = require('./lib');
const R = require('./rules');
const sms = require('./services/sms');
const push = require('./services/push');
const pay = require('./services/payments');
const { bad, notFound, forbidden, conflict } = L;

let db = null;
const init = (pool) => { db = pool; };

// ---------------------------------------------------------------- settings (cached 20 s)
let setCache = { at: 0, map: {} };
async function settings(force) {
  if (!force && Date.now() - setCache.at < 20e3) return setCache.map;
  const rows = await db.many('SELECT key, value FROM settings');
  setCache = { at: Date.now(), map: Object.fromEntries(rows.map((r) => [r.key, r.value])) };
  return setCache.map;
}
const resetSettings = () => { setCache.at = 0; };
const slotLabel = (S, code) => ((S.delivery_slots || []).find((s) => s.code === code) || { label: code }).label;

// ---------------------------------------------------------------- notifications
async function notify(t, userId, kind, title, body, data = {}, opts = {}) {
  const S = await settings();
  const wantSms = !!opts.sms && !!sms.templateEnv(kind) && S.switch_sms === true && sms.live();
  await t.query('INSERT INTO notifications(user_id, kind, title, body, data, sms) VALUES ($1,$2,$3,$4,$5,$6)', [userId, kind, title, body, JSON.stringify(data), wantSms]);
  // Push and SMS go out after the transaction, never blocking it.
  setImmediate(async () => {
    try {
      const toks = (await db.many('SELECT token FROM devices WHERE user_id = $1', [userId])).map((r) => r.token);
      const r = await push.send(toks, title, body, { kind, ...data });
      for (const d of r.dead) await db.query('DELETE FROM devices WHERE token = $1', [d]);
      // Each SMS kind has its own DLT-approved MSG91 flow (see docs/GO-LIVE.md, "SMS templates").
      const tpl = process.env[sms.templateEnv(kind)];
      if (wantSms && tpl) {
        const u = await db.one('SELECT phone FROM users WHERE id = $1', [userId]);
        await sms.sendFlow(u.phone, tpl, opts.smsVars || {});
      }
    } catch (e) { console.error('notify send failed', e.message); }
  });
}

// What to tell a customer when held money is released. In test mode nothing moved; with Razorpay the
// held amount goes back by itself (5–7 working days).
const moneyBack = () => (pay.live() ? 'Your money comes back to you in 5–7 working days.' : 'No money was taken.');

// ---------------------------------------------------------------- credit
async function creditBalance(t, uid) {
  return Number((await t.one('SELECT COALESCE(SUM(amount),0)::int AS b FROM credit_ledger WHERE customer_id = $1', [uid])).b);
}

// ---------------------------------------------------------------- matching partners to an address
// Circle first, then pincode, then area name. One row per partner: the most specific match.
// Customers see a partner owner's first name only (privacy policy).
const firstName = (n) => (n ? String(n).trim().split(/\s+/)[0] : null);

async function matchPartners(t, c, onlyPartner = null, anyStatus = false) {
  const S = await settings();
  const rows = await t.many(`SELECT a.*, p.business_name, p.slots, p.accepting, p.status AS pstatus, p.code, u.name AS owner_name, u.phone AS owner_phone,
      p.water_source, p.approved_at > now() - interval '30 days' AS is_new,
      (SELECT string_agg(COALESCE(NULLIF(x.name, ''), x.area_name, x.pincode), ', ' ORDER BY x.created_at) FROM areas x WHERE x.partner_id = p.id AND x.active) AS area_names
    FROM areas a JOIN partners p ON p.id = a.partner_id JOIN users u ON u.id = p.owner_id
    WHERE a.active AND ($2 OR p.status = 'approved') AND ($1::uuid IS NULL OR p.id = $1)`, [onlyPartner, anyStatus]);
  const best = new Map();
  for (const a of rows) {
    let rank = null, dist = null;
    if (a.kind === 'circle' && c.lat != null) { dist = L.distanceM(a.center_lat, a.center_lng, c.lat, c.lng); if (dist <= a.radius_m) rank = 0 + a.radius_m / 1e7; }
    else if (a.kind === 'pincode' && c.pincode && a.pincode === c.pincode) rank = 1;
    else if (a.kind === 'area' && c.area && a.area_name && a.area_name.trim().toLowerCase() === String(c.area).trim().toLowerCase()) rank = 2;
    if (rank == null) continue;
    const cur = best.get(a.partner_id);
    if (!cur || rank < cur.rank) best.set(a.partner_id, { rank, dist, area: a });
  }
  return [...best.values()].sort((x, y) => Math.floor(x.rank) - Math.floor(y.rank) || (x.dist || 0) - (y.dist || 0)).map(({ rank, dist, area: a }) => ({
    partnerId: a.partner_id, areaId: a.id, layer: ['circle', 'pincode', 'area'][Math.floor(rank)],
    name: a.business_name, owner: firstName(a.owner_name), phone: a.owner_phone, code: a.code, accepting: a.accepting,
    waterSource: a.water_source || null, areas: a.area_names || '', isNew: !!a.is_new,
    distanceKm: dist != null ? Math.round(dist / 100) / 10 : null,
    price: R.priceFor(a, c.floor || 0, c.has_lift, S.upper_floor_from), priceNormal: a.price_normal, priceUpper: a.price_upper,
    slots: (a.slots || []).map((s) => ({ code: s, label: slotLabel(S, s) })),
  }));
}

// ---------------------------------------------------------------- plans: projection
async function planExtras(t, planId) {
  const changes = (await t.many('SELECT date::text, bottles FROM day_changes WHERE plan_id = $1', [planId]));
  const pauses = (await t.many('SELECT from_date::text, days FROM pauses WHERE plan_id = $1', [planId]));
  return { changes, pauses };
}
// Days ahead with bottles, until bottles run out or validity ends.
function project(plan, changes, pauses, fromDate, reserved) {
  let left = plan.bottles - plan.bottles_used - (reserved || 0);
  const out = [];
  for (let d = fromDate; d <= plan.valid_till && left > 0 && out.length < 400; d = L.addDays(d, 1)) {
    const n = Math.min(R.bottlesFor(plan, d, changes, pauses), left);
    if (n > 0) { out.push({ date: d, bottles: n }); left -= n; }
  }
  return out;
}
const pdates = (p) => ({ ...p, start_date: L.dstr(p.start_date), valid_till: L.dstr(p.valid_till) });

// The partner and team member who deliver a plan on a date (JalLink moves, then leave cover).
async function deliverer(t, plan, date) {
  const mv = await t.one(`SELECT to_partner FROM moves WHERE (plan_id = $1 OR (plan_id IS NULL AND from_partner = $2))
    AND from_date <= $3 AND (to_date IS NULL OR to_date >= $3) ORDER BY created_at DESC LIMIT 1`, [plan.id, plan.partner_id, date]);
  if (mv) {
    const owner = await t.one(`SELECT id FROM partner_members WHERE partner_id = $1 AND role = 'owner'`, [mv.to_partner]);
    return { partnerId: mv.to_partner, memberId: owner && owner.id, extra: true };
  }
  let member = plan.member_id;
  if (member) {
    const lv = await t.one('SELECT cover_member_id FROM leaves WHERE member_id = $1 AND from_date <= $2 AND to_date >= $2 ORDER BY created_at DESC LIMIT 1', [member, date]);
    if (lv) member = lv.cover_member_id || (await t.one(`SELECT id FROM partner_members WHERE partner_id = $1 AND role = 'owner'`, [plan.partner_id])).id;
  }
  return { partnerId: plan.partner_id, memberId: member, extra: false };
}

// Create the delivery rows for a date (idempotent). Called at the cut-off for tomorrow and on demand.
async function materialize(date) {
  const plans = await db.many(`SELECT * FROM plans WHERE status = 'active' AND start_date <= $1 AND valid_till >= $1`, [date]);
  let made = 0;
  for (const p0 of plans) {
    const p = pdates(p0);
    await db.tx(async (t) => {
      const exists = await t.one('SELECT id FROM deliveries WHERE plan_id = $1 AND date = $2', [p.id, date]);
      if (exists) return;
      const { changes, pauses } = await planExtras(t, p.id);
      const reserved = Number((await t.one(`SELECT COALESCE(SUM(bottles),0)::int AS n FROM deliveries WHERE plan_id = $1 AND status IN ('scheduled','disputed')`, [p.id])).n);
      const want = R.bottlesFor(p, date, changes, pauses);
      const n = Math.min(want, p.bottles - p.bottles_used - reserved);
      if (n <= 0) return;
      const who = await deliverer(t, p, date);
      await t.query(`INSERT INTO deliveries(plan_id, customer_id, partner_id, member_id, date, slot, bottles, price, extra) VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9) ON CONFLICT DO NOTHING`,
        [p.id, p.customer_id, who.partnerId, who.memberId, date, p.slot, n, p.price, who.extra]);
      made++;
    });
  }
  // Bulk orders accepted for this date
  const bulks = await db.many(`SELECT b.* FROM bulk_orders b WHERE b.status = 'accepted' AND b.date = $1 AND NOT EXISTS (SELECT 1 FROM deliveries d WHERE d.bulk_id = b.id)`, [date]);
  for (const b of bulks) {
    const owner = await db.one(`SELECT id FROM partner_members WHERE partner_id = $1 AND role = 'owner'`, [b.partner_id]);
    await db.query(`INSERT INTO deliveries(bulk_id, customer_id, partner_id, member_id, date, slot, bottles, price) VALUES ($1,$2,$3,$4,$5,$6,$7,$8)`,
      [b.id, b.customer_id, b.partner_id, owner && owner.id, date, b.slot, b.bottles, b.price]);
    made++;
  }
  return made;
}
// Has the change cut-off for `date` passed? (8 PM the evening before, by default)
async function lockedFor(date) {
  const S = await settings();
  const now = L.clock.now();
  return now >= L.istTime(L.addDays(date, -1), S.change_cutoff_hour);
}

// ---------------------------------------------------------------- payments
async function capturePayment(t, payment) {
  await pay.capture(payment.gateway_payment, payment.amount);
  await t.query(`UPDATE payments SET status = 'captured', captured_at = now() WHERE id = $1`, [payment.id]);
}
async function releasePayment(t, payment, why) {
  if (payment.status === 'held') await pay.release(payment.gateway_payment);
  await t.query(`UPDATE payments SET status = 'released' WHERE id = $1 AND status IN ('created','held')`, [payment.id]);
  if (payment.credit_used > 0) await t.query(`INSERT INTO credit_ledger(customer_id, amount, kind, payment_id, note) VALUES ($1,$2,'returned',$3,$4)`, [payment.customer_id, payment.credit_used, payment.id, why]);
}

// Level credit: when a JalLink Benefits customer pays for a plan, each person holding one of their
// levels gets level_pct % of the plan's base price. Unused levels stay with JalLink.
async function payLevelCredits(t, plan, payment) {
  if (plan.mode !== 'benefits') return;
  const S = await settings();
  const levels = await t.many(`SELECT l.id, l.receiver_id, u.name FROM levels l JOIN users u ON u.id = l.giver_id WHERE l.giver_id = $1 AND l.status = 'active'`, [plan.customer_id]);
  for (const l of levels) {
    const amt = Math.round(payment.base * S.level_pct / 100);
    await t.query(`INSERT INTO credit_ledger(customer_id, amount, kind, level_id, payment_id, note) VALUES ($1,$2,'level',$3,$4,$5)`, [l.receiver_id, amt, l.id, payment.id, `From ${l.name || 'a JalLink customer'}'s plan`]);
    await notify(t, l.receiver_id, 'level_credit', `You got ${L.rupee(amt)} credit`, `${l.name || 'Someone'} bought a plan. It comes off your next plan.`, {});
  }
}

// Partner accepts (or a renewal is confirmed): money is taken and the plan starts.
async function activatePlan(t, plan, memberId) {
  const S = await settings();
  const payment = await t.one(`SELECT * FROM payments WHERE plan_id = $1 AND status = 'held'`, [plan.id]);
  if (!payment) throw conflict('not_paid', 'This request has no payment on hold.');
  await capturePayment(t, payment);
  const tomorrow = L.addDays(L.today(), 1);
  let start = L.dstr(plan.start_date) < tomorrow ? tomorrow : L.dstr(plan.start_date);
  let status = 'active';
  if (plan.renewal_of) {
    const prev = await t.one(`SELECT * FROM plans WHERE id = $1`, [plan.renewal_of]);
    if (prev && prev.status === 'active') status = 'queued_active';
  }
  const till = L.addDays(start, plan.valid_days - 1);
  if (status === 'queued_active') {
    // Starts when the current plan ends; dates are set then.
    await t.query(`UPDATE plans SET status = 'active', start_date = '2999-01-01', valid_till = '2999-12-31', accepted_at = now(), member_id = COALESCE($2, member_id) WHERE id = $1`, [plan.id, memberId]);
  } else {
    await t.query(`UPDATE plans SET status = 'active', start_date = $2, valid_till = $3, accepted_at = now(), member_id = COALESCE($4, member_id) WHERE id = $1`, [plan.id, start, till, memberId]);
  }
  await useFreeBottles(t, plan.customer_id, plan.free_used, { planId: plan.id });
  await rewardReferrer(t, plan);
  return { start, status };
}

// ---------------------------------------------------------------- free bottles (referral rewards)
async function freeBalance(t, customerId) {
  const r = await t.one('SELECT COALESCE(SUM(delta),0)::int AS n FROM free_bottles WHERE customer_id = $1', [customerId]);
  return r.n;
}
// Free bottles leave the balance only after the payment went through; never more than are there.
async function useFreeBottles(t, customerId, n, { planId = null, bulkId = null } = {}) {
  if (!(n > 0)) return 0;
  await t.query('SELECT 1 FROM customers WHERE user_id = $1 FOR UPDATE', [customerId]);
  const take = Math.min(n, await freeBalance(t, customerId));
  if (take > 0) await t.query(`INSERT INTO free_bottles(customer_id, delta, kind, plan_id, bulk_id, note) VALUES ($1,$2,$3,$4,$5,$6)`,
    [customerId, -take, bulkId ? 'bulk' : 'renewal', planId, bulkId, bulkId ? 'Used for a bulk order' : 'Used in plan renewal']);
  return take;
}
// A linked friend's renewal (any paid plan after their first) gives the friend who invited them 1 free bottle.
// Joining alone gives nothing. One reward per renewal (unique on the plan).
async function rewardReferrer(t, plan) {
  const c = await t.one('SELECT referred_by FROM customers WHERE user_id = $1', [plan.customer_id]);
  if (!c || !c.referred_by) return;
  const earlier = await t.one(`SELECT count(*)::int AS n FROM plans WHERE customer_id = $1 AND id <> $2 AND accepted_at IS NOT NULL AND status IN ('active','ended')`, [plan.customer_id, plan.id]);
  if (!earlier.n) return;
  const ref = await t.one(`SELECT u.id FROM users u WHERE u.id = $1 AND u.status = 'active'`, [c.referred_by]);
  if (!ref) return;
  const ins = await t.one(`INSERT INTO free_bottles(customer_id, delta, kind, friend_id, plan_id, note) VALUES ($1, 1, 'referral', $2, $3, 'Friend renewed')
    ON CONFLICT (plan_id) WHERE kind = 'referral' DO NOTHING RETURNING id`, [ref.id, plan.customer_id, plan.id]);
  if (ins) {
    const f = await t.one('SELECT name FROM users WHERE id = $1', [plan.customer_id]);
    await notify(t, ref.id, 'free_bottle', 'You got 1 free bottle', `${maskName(f && f.name)} renewed their plan. Use it on your next renewal or a bulk order.`, {});
  }
}
const maskName = (n) => { const s = String(n || '').trim(); return s ? s.slice(0, 2) + '***' : 'A friend'; };
// A queued renewal (start 2999) begins the day after `endDate`.
async function startQueued(t, customerId, endDate) {
  const q = await t.one(`SELECT * FROM plans WHERE customer_id = $1 AND status = 'active' AND start_date = '2999-01-01' ORDER BY created_at LIMIT 1`, [customerId]);
  if (!q) return null;
  const start = L.addDays(endDate, 1) <= L.today() ? L.addDays(L.today(), 1) : L.addDays(endDate, 1);
  await t.query(`UPDATE plans SET start_date = $2, valid_till = $3 WHERE id = $1`, [q.id, start, L.addDays(start, q.valid_days - 1)]);
  return q.id;
}
async function endPlan(t, plan, reason) {
  await t.query(`UPDATE plans SET status = 'ended', ended_at = now(), end_reason = $2 WHERE id = $1 AND status = 'active'`, [plan.id, reason]);
  await t.query(`UPDATE deliveries SET status = 'cancelled' WHERE plan_id = $1 AND status = 'scheduled' AND date > $2`, [plan.id, L.today()]);
  // Pending level requests sent while this plan was running end with it.
  const ended = await t.many(`UPDATE levels SET status = 'cancelled', ended_at = now(), end_reason = 'sender_plan_ended' WHERE status = 'pending' AND sender_plan_id = $1 RETURNING id`, [plan.id]);
  const next = await startQueued(t, plan.customer_id, L.today());
  if (!next && reason !== 'cancelled') await notify(t, plan.customer_id, 'plan_ended', 'Your plan has ended', reason === 'used' ? 'All bottles were delivered. Renew to keep your mornings going.' : 'Its validity ended. Buy a new plan to continue.', {});
  return { next, endedLevels: ended.length };
}

async function tellPartner(t, plan, title, body) {
  const p = await t.one('SELECT owner_id FROM partners WHERE id = $1', [plan.partner_id]);
  if (p) await notify(t, p.owner_id, 'customer_left', title, body, { planId: plan.id });
}

// ---------------------------------------------------------------- deliveries
async function markDelivered(t, delivery, memberId, lat, lng) {
  const S = await settings();
  const until = new Date(L.clock.now().getTime() + S.report_window_hours * 3600e3);
  await t.query(`UPDATE deliveries SET status = 'delivered', delivered_at = $2, delivered_by = $3, lat = $4, lng = $5, report_until = $6 WHERE id = $1`,
    [delivery.id, L.clock.now(), memberId, lat, lng, until]);
  const earning = delivery.bottles * delivery.price;
  await t.query(`INSERT INTO wallet_ledger(partner_id, amount, kind, delivery_id, member_id, available_at) VALUES ($1,$2,'delivery',$3,$4,$5)
    ON CONFLICT (delivery_id) WHERE kind = 'delivery' DO UPDATE SET available_at = EXCLUDED.available_at, member_id = EXCLUDED.member_id`,
    [delivery.partner_id, earning, delivery.id, memberId, until]);
  await addLifetime(t, delivery.partner_id, delivery.bottles);
  if (delivery.plan_id) {
    const p = await t.one(`UPDATE plans SET bottles_used = bottles_used + $2 WHERE id = $1 RETURNING *`, [delivery.plan_id, delivery.bottles]);
    if (p.bottles_used >= p.bottles) await endPlan(t, p, 'used');
  } else {
    await t.query(`UPDATE bulk_orders SET status = 'delivered' WHERE id = $1`, [delivery.bulk_id]);
  }
  const partner = await t.one('SELECT business_name FROM partners WHERE id = $1', [delivery.partner_id]);
  const n = delivery.bottles;
  await notify(t, delivery.customer_id, 'delivered', `${n} bottle${n > 1 ? 's' : ''} delivered`,
    `${partner.business_name} delivered at ${L.fmtTime(L.clock.now())}. Not received? Report until ${L.fmtTime(until)}.`,
    { deliveryId: delivery.id }, { sms: true, smsTemplate: 'MSG91_DELIVERY_TEMPLATE', smsVars: { var1: String(n), var2: partner.business_name, var3: L.fmtTime(until) } });
}

async function addLifetime(t, partnerId, n) {
  const S = await settings();
  const p = await t.one(`UPDATE partners SET lifetime_bottles = lifetime_bottles + $2 WHERE id = $1 RETURNING id, lifetime_bottles, stage, owner_id`, [partnerId, n]);
  const stage = R.stageFor(p.lifetime_bottles, S.stages);
  if (n > 0 && stage !== p.stage && stage !== 'silver') {
    const def = S.stages.find((s) => s.code === stage);
    // Record every stage passed (a big jump may pass two).
    for (const st of S.stages.filter((s) => s.from <= p.lifetime_bottles)) {
      await t.query(`INSERT INTO stage_events(partner_id, stage, bottles, reward, status) VALUES ($1,$2,$3,$4,$5) ON CONFLICT DO NOTHING`,
        [partnerId, st.code, p.lifetime_bottles, st.reward_paise || 0, 'to_approve']);
    }
    await t.query('UPDATE partners SET stage = $2 WHERE id = $1', [partnerId, stage]);
    await notify(t, p.owner_id, 'stage', `You reached ${def.name}`, def.reward_paise ? `${L.rupee(def.reward_paise)} reward comes to your wallet after JalLink checks your deliveries.` : `${def.benefit}. Choose one in Stage; JalLink arranges it after checking.`, { stage });
  }
}

// Customer-right dispute or missed delivery: the bottle goes back and the plan gets a day more.
async function giveBottleBack(t, delivery) {
  if (delivery.plan_id) {
    if (delivery.status === 'delivered' || delivery.status === 'disputed') {
      await t.query(`UPDATE plans SET bottles_used = GREATEST(0, bottles_used - $2) WHERE id = $1`, [delivery.plan_id, delivery.bottles]);
      // A plan that had ended because of this bottle comes back.
      await t.query(`UPDATE plans SET status = 'active', ended_at = NULL, end_reason = NULL WHERE id = $1 AND status = 'ended' AND end_reason = 'used'`, [delivery.plan_id]);
    }
    await t.query(`UPDATE plans SET valid_till = valid_till + 1 WHERE id = $1`, [delivery.plan_id]);
  }
  if (delivery.status === 'delivered' || delivery.status === 'disputed') {
    await t.query(`DELETE FROM wallet_ledger WHERE delivery_id = $1 AND kind = 'delivery'`, [delivery.id]);
    await t.query(`UPDATE partners SET lifetime_bottles = GREATEST(0, lifetime_bottles - $2) WHERE id = $1`, [delivery.partner_id, delivery.bottles]);
  }
}

// ---------------------------------------------------------------- wallet
async function wallet(t, partnerId) {
  const now = L.clock.now();
  const r = await t.one(`SELECT
      COALESCE(SUM(amount) FILTER (WHERE available_at IS NOT NULL AND available_at <= $2),0)::int AS available,
      COALESCE(SUM(amount) FILTER (WHERE available_at > $2),0)::int AS checking,
      COALESCE(SUM(amount) FILTER (WHERE available_at IS NULL),0)::int AS held
    FROM wallet_ledger WHERE partner_id = $1`, [partnerId, now]);
  return r;
}


// Deletes a person's account: running plans end (no refund), held payments are released, levels and
// credit end, address and personal details are wiped. Phone and money records stay, as the law requires.
async function deleteAccount(t, userId) {
  for (const p of await t.many(`SELECT * FROM plans WHERE customer_id = $1 AND status = 'active'`, [userId])) {
    await endPlan(t, p, 'cancelled');
    await tellPartner(t, p, 'A customer closed their JalLink account', 'Their stops are removed from your list from tomorrow.');
  }
  for (const p of await t.many(`SELECT * FROM plans WHERE customer_id = $1 AND status = 'requested'`, [userId])) {
    await t.query(`UPDATE plans SET status = 'cancelled' WHERE id = $1`, [p.id]);
    const pm = await t.one('SELECT * FROM payments WHERE plan_id = $1', [p.id]);
    if (pm) await releasePayment(t, pm, 'Account deleted');
  }
  await t.query(`UPDATE levels SET status = 'ended', ended_at = now(), end_reason = 'account_deleted' WHERE status IN ('pending','active') AND (giver_id = $1 OR receiver_id = $1)`, [userId]);
  const bal = await creditBalance(t, userId);
  if (bal) await t.query(`INSERT INTO credit_ledger(customer_id, amount, kind, note) VALUES ($1,$2,'adjust','Account deleted')`, [userId, -bal]);
  // Unused free bottles expire; the business listing is removed; partners are told.
  const fb = await freeBalance(t, userId);
  if (fb > 0) await t.query(`INSERT INTO free_bottles(customer_id, delta, kind, note) VALUES ($1,$2,'expired','Account deleted')`, [userId, -fb]);
  await t.query(`UPDATE biz_listings SET status = 'removed', removed_at = now() WHERE owner_id = $1 AND status <> 'removed'`, [userId]);
  await t.query(`UPDATE partner_members SET status = 'removed' WHERE user_id = $1`, [userId]);
  await t.query(`UPDATE customers SET lat = NULL, lng = NULL, society = NULL, flat = NULL, road = NULL, landmark = NULL, area = NULL, pincode = NULL, delivery_note = NULL WHERE user_id = $1`, [userId]);
  await t.query(`UPDATE users SET status = 'deleted', deleted_at = now(), name = NULL, email = NULL, emergency_phone = NULL WHERE id = $1`, [userId]);
  await t.query('DELETE FROM devices WHERE user_id = $1', [userId]);
  await t.query('DELETE FROM waitlist WHERE user_id = $1', [userId]);
}

module.exports = { moneyBack,
  deleteAccount, freeBalance, useFreeBottles, rewardReferrer, maskName, tellPartner, init, settings, resetSettings, slotLabel, notify, creditBalance, matchPartners, planExtras, project, pdates, deliverer, materialize, lockedFor,
  capturePayment, releasePayment, payLevelCredits, activatePlan, startQueued, endPlan, markDelivered, addLifetime, giveBottleBack, wallet };
