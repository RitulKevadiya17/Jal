'use strict';
// Scheduled work. Runs every minute; each daily job runs once per IST date (tracked in job_runs),
// so a server that slept catches up when it wakes.
const L = require('./lib');
const R = require('./rules');
const core = require('./core');
const ops = require('./ops');
let db = null, timer = null, running = false;
const init = (pool) => { db = pool; };

async function once(name, fn) {
  const key = `${name}:${L.today()}`;
  const done = await db.one('SELECT 1 FROM job_runs WHERE name = $1', [key]);
  if (done) return false;
  await fn();
  await db.query('INSERT INTO job_runs(name, last_at) VALUES ($1, now()) ON CONFLICT (name) DO UPDATE SET last_at = now()', [key]);
  return true;
}

// Backup for the webhook: a Razorpay payment the app could not confirm (phone closed, no network)
// is picked up from Razorpay a few minutes later.
async function reconcilePayments() {
  const pay = require('./services/payments');
  if (!pay.live()) return;
  const rows = await db.many(`SELECT * FROM payments WHERE gateway = 'razorpay' AND status = 'created' AND created_at < now() - interval '3 minutes' AND created_at > now() - interval '2 hours' LIMIT 20`);
  for (const p of rows) {
    try {
      const items = await pay.orderPayments(p.gateway_order);
      const ok = items.find((x) => x.status === 'authorized' && Number(x.amount) === p.amount);
      if (!ok) continue;
      await db.tx(async (t) => {
        const cur = await t.one('SELECT * FROM payments WHERE id = $1 FOR UPDATE', [p.id]);
        if (cur.status === 'created') await ops.paymentHeld(t, cur, ok.id);
      });
    } catch (e) { console.error('reconcile', p.id, e.message); }
  }
}

async function expireRequests() {
  const now = L.clock.now();
  for (const p of await db.many(`SELECT * FROM plans WHERE status = 'requested' AND request_expires_at < $1`, [now])) {
    await db.tx(async (t) => {
      const r = await t.one(`UPDATE plans SET status = 'expired', ended_at = now(), end_reason = 'not_answered' WHERE id = $1 AND status = 'requested' RETURNING id`, [p.id]);
      if (!r) return;
      const pay = await t.one('SELECT * FROM payments WHERE plan_id = $1', [p.id]);
      if (pay) await core.releasePayment(t, pay, 'Partner did not answer');
      if (pay && pay.status === 'held') {
        const partner = await t.one('SELECT business_name FROM partners WHERE id = $1', [p.partner_id]);
        await core.notify(t, p.customer_id, 'expired', `${partner.business_name} didn’t answer in time`, core.moneyBack() + ' Ask again, call them, or choose another partner.', { planId: p.id });
      }
    });
  }
  for (const b of await db.many(`SELECT * FROM bulk_orders WHERE status = 'requested' AND request_expires_at < $1`, [now])) {
    await db.tx(async (t) => {
      await t.query(`UPDATE bulk_orders SET status = 'expired' WHERE id = $1`, [b.id]);
      const pay = await t.one('SELECT * FROM payments WHERE bulk_id = $1', [b.id]);
      if (pay) await core.releasePayment(t, pay, 'Partner did not answer');
      if (pay && pay.status === 'held') await core.notify(t, b.customer_id, 'expired', 'Bulk order not answered', core.moneyBack(), { bulkId: b.id });
    });
  }
}

// Evening reminder for tomorrow (customers who keep it on).
async function reminders() {
  const S = await core.settings();
  const tomorrow = L.addDays(L.today(), 1);
  const plans = await db.many(`SELECT p.* FROM plans p JOIN customers c ON c.user_id = p.customer_id WHERE p.status = 'active' AND p.start_date <= $1 AND p.valid_till >= $1 AND (c.notify->>'reminder')::boolean`, [tomorrow]);
  for (const p0 of plans) {
    const p = core.pdates(p0);
    const { changes, pauses } = await core.planExtras(db, p.id);
    const n = Math.min(R.bottlesFor(p, tomorrow, changes, pauses), p.bottles - p.bottles_used);
    if (n > 0) await core.notify(db, p.customer_id, 'reminder', `Tomorrow: ${n} bottle${n > 1 ? 's' : ''}, ${core.slotLabel(S, p.slot)}`, `Change or skip by ${S.change_cutoff_hour > 12 ? S.change_cutoff_hour - 12 + ' PM' : S.change_cutoff_hour + ' AM'} today.`, { date: tomorrow });
  }
}

// 9 PM: "not received" reports the partner didn't fix today go to the customer (bottle back, +1 day).
// Reports where the partner says he delivered wait for an admin.
async function settleDisputes() {
  const { hour } = L.istParts();
  const cutoff = L.istTime(hour >= 21 ? L.today() : L.addDays(L.today(), -1), 21); // the last 9 PM that has passed
  for (const dis of await db.many(`SELECT * FROM disputes WHERE status = 'open' AND COALESCE(partner_reply,'') <> 'did_deliver' AND created_at < $1`, [cutoff])) {
    await db.tx(async (t) => {
      const d = await t.one('SELECT * FROM deliveries WHERE id = $1', [dis.delivery_id]);
      await core.giveBottleBack(t, d);
      await t.query(`UPDATE deliveries SET status = 'missed' WHERE id = $1`, [d.id]);
      await t.query(`UPDATE disputes SET status = 'customer_right', resolved_at = now() WHERE id = $1`, [dis.id]);
      await core.notify(t, dis.customer_id, 'dispute_done', 'The bottle is back in your plan', 'It wasn’t brought today, so your plan end date moved by a day.', {});
    });
  }
}

// 11:30 PM: stops not delivered today are missed. The bottle stays in the plan and the plan gets a day more.
async function markMissed() {
  const { hour, minute } = L.istParts();
  const lateToday = hour > 23 || (hour === 23 && minute >= 30);
  for (const d of await db.many(`SELECT * FROM deliveries WHERE status = 'scheduled' AND (date < $1 OR ($2 AND date = $1))`, [L.today(), lateToday])) {
    await db.tx(async (t) => {
      await core.giveBottleBack(t, d);
      await t.query(`UPDATE deliveries SET status = 'missed' WHERE id = $1`, [d.id]);
      if (d.plan_id) await core.notify(t, d.customer_id, 'missed', 'Today’s bottle was not delivered', 'It stays in your plan and your end date moved by a day.', {});
    });
  }
}

async function daily() {
  const S = await core.settings();
  const today = L.today();
  await markMissed();      // catch up if the server slept through 11:30 PM
  await settleDisputes();  // and through 9 PM
  // Plans past validity end; bottles left are lost.
  for (const p of await db.many(`SELECT * FROM plans WHERE status = 'active' AND valid_till < $1 AND start_date < '2999-01-01'`, [today])) {
    await db.tx((t) => core.endPlan(t, p, 'validity'));
  }
  // Levels end when the giver has had no plan for level_inactive_days.
  await db.query(`UPDATE levels l SET status = 'ended', ended_at = now(), end_reason = 'giver_inactive' WHERE l.status = 'active'
    AND NOT EXISTS (SELECT 1 FROM plans p WHERE p.customer_id = l.giver_id AND (p.status = 'active' OR p.ended_at > now() - make_interval(days => $1)))`, [S.level_inactive_days]);
  // Partner referrals: qualify, or fail after the window.
  const rule = S.referral_rule;
  for (const r of await db.many(`SELECT r.*, p.approved_at FROM partner_referrals r JOIN partners p ON p.id = r.referred_partner WHERE r.status = 'tracking' AND p.approved_at IS NOT NULL`)) {
    const start = L.dstr(r.approved_at);
    const good = await db.one(`SELECT count(*)::int AS n FROM (SELECT date FROM deliveries WHERE partner_id = $1 AND status = 'delivered' AND date BETWEEN $2 AND $3 GROUP BY date HAVING SUM(bottles) >= $4) x`,
      [r.referred_partner, start, L.addDays(start, rule.within - 1), rule.min_bottles]);
    // Tempo partners only, with the RC checked by JalLink.
    const pv = await db.one(`SELECT p.vehicle, (SELECT status FROM partner_documents d WHERE d.partner_id = p.id AND d.kind = 'rc') AS rc FROM partners p WHERE p.id = $1`, [r.referred_partner]);
    if (rule.tempo_only && pv.vehicle && pv.vehicle !== 'tempo') { await db.query(`UPDATE partner_referrals SET status = 'not_tempo' WHERE id = $1`, [r.id]); continue; }
    if (good.n >= rule.days && (!rule.tempo_only || (pv.vehicle === 'tempo' && pv.rc === 'verified'))) await db.query(`UPDATE partner_referrals SET status = 'qualified' WHERE id = $1`, [r.id]);
    else if (L.daysBetween(start, today) >= rule.within) await db.query(`UPDATE partner_referrals SET status = 'failed' WHERE id = $1`, [r.id]);
  }
  // ₹30 platform charge from Gold, for yesterday's working day.
  await db.tx((t) => ops.platformCharges(t, L.addDays(today, -1)));
  // Suspensions end by themselves.
  await db.query(`UPDATE partners SET suspended_until = NULL WHERE suspended_until < $1`, [today]);
  // Autopay on: notice before the renewal (the customer still taps Pay until mandates are set up).
  for (const p0 of await db.many(`SELECT p.* FROM plans p JOIN customers c ON c.user_id = p.customer_id WHERE c.autopay_on AND p.status = 'active' AND p.start_date < '2999-01-01'
      AND NOT EXISTS (SELECT 1 FROM plans q WHERE q.renewal_of = p.id AND q.status IN ('active','requested'))`)) {
    const p = core.pdates(p0);
    const { changes, pauses } = await core.planExtras(db, p.id);
    const f = core.project(p, changes, pauses, today, 0);
    const end = f.length ? f[f.length - 1].date : today;
    if (L.daysBetween(today, end) === S.autopay_notice_days) {
      const free = await core.freeBalance(db, p.customer_id);
      await core.notify(db, p.customer_id, 'autopay_notice', `Plan renews in ${S.autopay_notice_days} days`, `${p.bottles} bottles${free ? `, ${Math.min(free, p.bottles)} free bottles used` : ''}. Change or turn off Autopay in Wallet.`, { planId: p.id });
    }
  }
  // Renewal reminder 3 days before the plan's bottles run out (no AutoPay: one tap to pay).
  for (const p0 of await db.many(`SELECT * FROM plans p WHERE status = 'active' AND renews AND start_date < '2999-01-01'
      AND NOT EXISTS (SELECT 1 FROM plans q WHERE q.renewal_of = p.id AND q.status IN ('active','requested'))`)) {
    const p = core.pdates(p0);
    const { changes, pauses } = await core.planExtras(db, p.id);
    const f = core.project(p, changes, pauses, today, 0);
    const end = f.length ? f[f.length - 1].date : today;
    if (L.daysBetween(today, end) === 3 || (f.length && L.daysBetween(today, p.valid_till) === 3)) {
      await core.notify(db, p.customer_id, 'renew', 'Your plan ends in 3 days', 'Renew now so deliveries don’t stop. You pay only when you tap.', { planId: p.id });
    }
  }
}

async function runAll(force) {
  if (running) return { busy: true };
  running = true;
  const did = [];
  try {
    const { hour, minute } = L.istParts();
    const S = await core.settings();
    await reconcilePayments();
    await expireRequests(); did.push('expire');
    await db.tx((t) => ops.liveTick(t));
    for (const d of [L.today(), L.addDays(L.today(), 1)]) {
      if (await db.one('SELECT 1 FROM partner_days WHERE date = $1 LIMIT 1', [d])) await db.tx((t) => ops.coverOffDays(t, d));
    }
    if (await once('mat_today', () => core.materialize(L.today()))) did.push('materialize_today');
    if (hour >= S.change_cutoff_hour && await once('mat_tomorrow', () => core.materialize(L.addDays(L.today(), 1)))) did.push('materialize_tomorrow');
    if (hour >= 19 && hour < S.change_cutoff_hour && await once('reminders', reminders)) did.push('reminders');
    if (hour >= 21 && await once('settle', settleDisputes)) did.push('settle_disputes');
    if ((hour > 23 || (hour === 23 && minute >= 30)) && await once('missed', markMissed)) did.push('missed');
    if (await once('daily', daily)) did.push('daily');
  } catch (e) { console.error('jobs failed', e); if (core.onAlert) core.onAlert(`daily jobs failed: ${String(e.message || e).slice(0, 200)}`); }
  finally { running = false; }
  return { did };
}
function stop() { if (timer) clearInterval(timer); timer = null; }
function start() { timer = setInterval(() => runAll(false), 60e3); setTimeout(() => runAll(false), 3000); }
module.exports = { init, start, stop, runAll, expireRequests, settleDisputes, markMissed, daily, reminders };
