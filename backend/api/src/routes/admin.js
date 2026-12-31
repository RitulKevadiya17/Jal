'use strict';
const L = require('../lib');
const payouts = require('../services/payouts');
const sms = require('../services/sms');
const push = require('../services/push');
const pay = require('../services/payments');
const { bad, notFound, conflict } = L;

module.exports = ({ db, route, core, can }) => {
  const audit = (t, admin, action, entity, id, detail = {}) => t.query('INSERT INTO audit_log(admin_id, action, entity, entity_id, detail) VALUES ($1,$2,$3,$4,$5)', [admin.id, action, entity, id ? String(id) : null, JSON.stringify(detail)]);
  const like = (q) => `%${String(q || '').trim().replace(/[%_]/g, '')}%`;

  route('GET', '/admin/me', 'admin', async ({ admin }) => ({ name: admin.name, role: admin.role, phone: admin.phone,
    can: Object.fromEntries(['partners', 'customers', 'disputes', 'moves', 'money', 'stages', 'settings', 'admins', 'managers', 'support'].map((p) => [p, can(admin.role, p)])),
    services: { sms: sms.live(), push: push.live(), payments: pay.live(), payouts: payouts.live(), maps: !!process.env.GOOGLE_MAPS_KEY } }));

  // ---------------------------------------------------------------- today
  route('GET', '/admin/today', 'admin', async () => {
    const today = L.today();
    await core.materialize(today);
    const d = await db.one(`SELECT COALESCE(SUM(bottles) FILTER (WHERE status = 'delivered'),0)::int AS delivered, COALESCE(SUM(bottles) FILTER (WHERE status <> 'cancelled'),0)::int AS planned,
      COALESCE(SUM(bottles) FILTER (WHERE status = 'scheduled'),0)::int AS left FROM deliveries WHERE date = $1`, [today]);
    const money = await db.one(`SELECT COALESCE(SUM(amount) FILTER (WHERE status = 'captured' AND captured_at >= $1),0)::int AS collected FROM payments`, [L.istTime(today, 0)]);
    const partners = await db.one(`SELECT count(*) FILTER (WHERE status = 'approved')::int AS approved, count(*) FILTER (WHERE status = 'pending')::int AS waiting,
      (SELECT count(DISTINCT partner_id)::int FROM partner_members WHERE on_duty AND status = 'active') AS on_duty FROM partners`);
    const disputes = await db.many(`SELECT d.id, d.reason, d.partner_reply, d.created_at, u.name AS customer, p.business_name AS partner, dl.bottles FROM disputes d JOIN users u ON u.id = d.customer_id
      JOIN partners p ON p.id = d.partner_id JOIN deliveries dl ON dl.id = d.delivery_id WHERE d.status = 'open' ORDER BY d.created_at LIMIT 10`);
    const newPartners = await db.many(`SELECT p.id, p.business_name, p.created_at, u.name, (SELECT string_agg(name, ', ') FROM areas a WHERE a.partner_id = p.id AND a.active) AS areas FROM partners p JOIN users u ON u.id = p.owner_id WHERE p.status = 'pending' ORDER BY p.created_at LIMIT 10`);
    const wds = await db.many(`SELECT w.id, w.amount, w.requested_at, p.business_name, p.bank_last4 FROM withdrawals w JOIN partners p ON p.id = w.partner_id WHERE w.status = 'requested' ORDER BY w.requested_at LIMIT 10`);
    const stages = await db.many(`SELECT e.id, e.stage, e.reward, e.status, p.business_name, e.bottles FROM stage_events e JOIN partners p ON p.id = e.partner_id WHERE e.status IN ('to_pay','to_arrange') ORDER BY e.created_at LIMIT 10`);
    const refs = await db.many(`SELECT r.id, p.business_name AS referred, rp.business_name AS referrer FROM partner_referrals r JOIN partners p ON p.id = r.referred_partner JOIN partners rp ON rp.id = r.referrer_partner WHERE r.status = 'qualified'`);
    const support = await db.many(`SELECT s.id, s.kind, s.message, s.created_at, u.name, u.phone FROM support_requests s JOIN users u ON u.id = s.user_id WHERE s.status = 'open' ORDER BY s.created_at LIMIT 10`);
    const customers = await db.one(`SELECT count(*)::int AS n FROM plans WHERE status = 'active'`);
    // People waiting for JalLink, by city and area: where to find partners next.
    const waiting = await db.many(`SELECT coalesce(nullif(trim(w.city), ''), 'Unknown city') AS city, coalesce(nullif(trim(w.area), ''), '—') AS area, count(*)::int AS n,
      max(w.created_at) AS latest FROM waitlist w JOIN users u ON u.id = w.user_id WHERE w.notified_at IS NULL AND u.status = 'active'
      GROUP BY 1, 2 ORDER BY n DESC, latest DESC LIMIT 12`);
    return { waiting, date: today, deliveries: d, collected: money.collected, partners, activePlans: customers.n, disputes, newPartners, withdrawals: wds, stages, referrals: refs, support };
  });

  // ---------------------------------------------------------------- partners
  route('GET', '/admin/partners', 'admin', async ({ query }) => {
    const status = ['pending', 'approved', 'suspended', 'closed'].includes(query.status) ? query.status : null;
    const rows = await db.many(`SELECT p.id, p.code, p.business_name, p.status, p.stage, p.lifetime_bottles, p.created_at, p.extra_deliveries, u.name, u.phone, mg.name AS manager,
        (SELECT string_agg(a.name || ' ₹' || (a.price_normal/100) || '/' || (a.price_upper/100), ', ') FROM areas a WHERE a.partner_id = p.id AND a.active) AS areas,
        (SELECT count(*)::int FROM plans pl WHERE pl.partner_id = p.id AND pl.status = 'active') AS customers
      FROM partners p JOIN users u ON u.id = p.owner_id LEFT JOIN managers mg ON mg.id = u.manager_id
      WHERE ($1::text IS NULL OR p.status = $1) AND ($2 = '%%' OR p.business_name ILIKE $2 OR u.phone ILIKE $2 OR u.name ILIKE $2) ORDER BY p.created_at DESC LIMIT 200`, [status, like(query.q)]);
    const counts = await db.one(`SELECT count(*) FILTER (WHERE status = 'pending')::int AS pending, count(*) FILTER (WHERE status = 'approved')::int AS approved, count(*) FILTER (WHERE status = 'suspended')::int AS suspended FROM partners`);
    return { partners: rows, counts };
  });
  route('GET', '/admin/partners/:id', 'admin', async ({ params }) => {
    const p = await db.one(`SELECT p.*, u.name, u.phone, u.emergency_phone, mg.name AS manager FROM partners p JOIN users u ON u.id = p.owner_id LEFT JOIN managers mg ON mg.id = u.manager_id WHERE p.id = $1`, [params.id]);
    if (!p) throw notFound();
    delete p.bank_account_enc; delete p.pan_enc;
    const areas = await db.many(`SELECT a.*, (SELECT count(*)::int FROM plans pl WHERE pl.area_id = a.id AND pl.status = 'active') AS customers FROM areas a WHERE a.partner_id = $1 AND a.active`, [p.id]);
    const team = await db.many(`SELECT id, name, phone, role, route_no, status, on_duty FROM partner_members WHERE partner_id = $1 AND status <> 'removed' ORDER BY role DESC, route_no`, [p.id]);
    const w = await core.wallet(db, p.id);
    const disputes = await db.one(`SELECT count(*) FILTER (WHERE status = 'customer_right' AND resolved_at > now() - interval '30 days')::int AS lost30, count(*) FILTER (WHERE status = 'open')::int AS open FROM disputes WHERE partner_id = $1`, [p.id]);
    const moves = await db.many(`SELECT m.*, tp.business_name AS to_name FROM moves m JOIN partners tp ON tp.id = m.to_partner WHERE m.from_partner = $1 AND (m.to_date IS NULL OR m.to_date >= $2)`, [p.id, L.today()]);
    return { partner: p, areas, team, wallet: w, disputes, moves };
  });
  route('POST', '/admin/partners/:id/:action', 'admin:partners', async ({ admin, params, body }) => db.tx(async (t) => {
    const p = await t.one('SELECT * FROM partners WHERE id = $1 FOR UPDATE', [params.id]);
    if (!p) throw notFound();
    const a = params.action;
    if (a === 'approve') {
      const areas = await t.one('SELECT count(*)::int AS n FROM areas WHERE partner_id = $1 AND active', [p.id]);
      if (!areas.n || !p.slots.length) throw conflict('incomplete', 'The partner has not added areas and delivery times yet.');
      await t.query(`UPDATE partners SET status = 'approved', approved_at = COALESCE(approved_at, now()), suspended_reason = NULL WHERE id = $1`, [p.id]);
      await core.notify(t, p.owner_id, 'approved', 'You are live on JalLink', 'Customers in your areas can now see you and ask for plans.', {}, { sms: true });
      // People waiting nearby are told.
      const waiting = await t.many(`SELECT w.user_id, w.lat, w.lng, w.pincode, w.area, c.floor, c.has_lift FROM waitlist w JOIN customers c ON c.user_id = w.user_id WHERE w.notified_at IS NULL`);
      for (const w of waiting) {
        const m = await core.matchPartners(t, w, p.id);
        if (m.length) { await core.notify(t, w.user_id, 'partner_near', `${p.business_name} now delivers to you`, 'Open JalLink to choose a plan.', { partnerId: p.id }); await t.query('UPDATE waitlist SET notified_at = now() WHERE user_id = $1', [w.user_id]); }
      }
    } else if (a === 'suspend') {
      await t.query(`UPDATE partners SET status = 'suspended', suspended_reason = $2 WHERE id = $1`, [p.id, String(body.reason || '').slice(0, 300) || null]);
    } else if (a === 'reactivate') {
      await t.query(`UPDATE partners SET status = 'approved', suspended_reason = NULL WHERE id = $1`, [p.id]);
    } else throw notFound();
    await audit(t, admin, 'partner_' + a, 'partner', p.id, { reason: body.reason });
    return { ok: true };
  }));
  // Move a partner's deliveries (all, or one customer's plan) to another partner for some days or for good.
  route('POST', '/admin/moves', 'admin:moves', async ({ admin, body }) => db.tx(async (t) => {
    const from = await t.one('SELECT * FROM partners WHERE id = $1', [body.fromPartner]);
    const to = await t.one(`SELECT * FROM partners WHERE id = $1 AND status = 'approved'`, [body.toPartner]);
    if (!from || !to || from.id === to.id) throw bad('partners', 'Choose two different approved partners.');
    const fromDate = String(body.from || ''), toDate = body.to ? String(body.to) : null;
    if (fromDate < L.today() || (toDate && toDate < fromDate)) throw bad('dates', 'Choose dates from today.');
    const m = await t.one(`INSERT INTO moves(from_partner, to_partner, plan_id, from_date, to_date, reason, admin_id) VALUES ($1,$2,$3,$4,$5,$6,$7) RETURNING id`,
      [from.id, to.id, body.planId || null, fromDate, toDate, String(body.reason || '') || null, admin.id]);
    // Deliveries already made for those days move too.
    const owner = await t.one(`SELECT id FROM partner_members WHERE partner_id = $1 AND role = 'owner'`, [to.id]);
    const moved = await t.many(`UPDATE deliveries SET partner_id = $2, member_id = $3, extra = true WHERE partner_id = $1 AND status = 'scheduled' AND date >= $4 AND ($5::date IS NULL OR date <= $5)
      AND ($6::uuid IS NULL OR plan_id = $6) RETURNING customer_id`, [from.id, to.id, owner.id, fromDate, toDate, body.planId || null]);
    const customers = await t.many(`SELECT DISTINCT customer_id FROM plans WHERE partner_id = $1 AND status = 'active' AND ($2::uuid IS NULL OR id = $2)`, [from.id, body.planId || null]);
    for (const c of customers) await core.notify(t, c.customer_id, 'moved', `${to.business_name} will deliver your water`, toDate ? `From ${L.fmtDate(fromDate)} to ${L.fmtDate(toDate)}. Same plan and price.` : `From ${L.fmtDate(fromDate)}. Same plan and price.`, {});
    await core.notify(t, to.owner_id, 'extra', 'Extra deliveries from JalLink', `${customers.length} customers from ${L.fmtDate(fromDate)}. They are on your Today list.`, {});
    await audit(t, admin, 'move', 'partner', from.id, { to: to.id, plan: body.planId, from: fromDate, to_date: toDate });
    return { ok: true, id: m.id, customers: customers.length, deliveriesMoved: moved.length };
  }));
  route('DELETE', '/admin/moves/:id', 'admin:moves', async ({ admin, params }) => {
    const m = await db.one('UPDATE moves SET to_date = $2 WHERE id = $1 RETURNING *', [params.id, L.addDays(L.today(), -1)]);
    if (!m) throw notFound();
    await audit(db, admin, 'move_end', 'move', m.id);
    return { ok: true };
  });

  // ---------------------------------------------------------------- customers
  route('GET', '/admin/customers', 'admin', async ({ query }) => ({
    customers: await db.many(`SELECT u.id, u.name, u.phone, c.mode, c.area, c.society, pl.bottles, pl.bottles_used, pl.schedule, pl.valid_till, p.business_name AS partner, mg.name AS manager
      FROM users u JOIN customers c ON c.user_id = u.id LEFT JOIN LATERAL (SELECT * FROM plans x WHERE x.customer_id = u.id AND x.status = 'active' AND x.start_date < '2999-01-01' LIMIT 1) pl ON true
      LEFT JOIN partners p ON p.id = pl.partner_id LEFT JOIN managers mg ON mg.id = u.manager_id
      WHERE u.status = 'active' AND ($1 = '%%' OR u.name ILIKE $1 OR u.phone ILIKE $1 OR c.society ILIKE $1) ORDER BY u.created_at DESC LIMIT 200`, [like(query.q)]),
  }));
  route('GET', '/admin/customers/:id', 'admin', async ({ params }) => {
    const u = await db.one(`SELECT u.*, c.*, mg.name AS manager FROM users u JOIN customers c ON c.user_id = u.id LEFT JOIN managers mg ON mg.id = u.manager_id WHERE u.id = $1`, [params.id]);
    if (!u) throw notFound();
    const plans = await db.many(`SELECT pl.*, p.business_name FROM plans pl JOIN partners p ON p.id = pl.partner_id WHERE pl.customer_id = $1 ORDER BY pl.created_at DESC LIMIT 20`, [u.id]);
    const levels = await db.many(`SELECT l.status, l.giver_id = $1 AS gives, COALESCE(g.name, g.phone) AS giver, COALESCE(r.name, r.phone) AS receiver FROM levels l JOIN users g ON g.id = l.giver_id JOIN users r ON r.id = l.receiver_id WHERE (l.giver_id = $1 OR l.receiver_id = $1) AND l.status IN ('pending','active')`, [u.id]);
    return { customer: u, plans: plans.map(core.pdates), levels, credit: await core.creditBalance(db, u.id) };
  });
  // Support actions: mode fix, address move (plan moves to a partner who serves the new place), extra pause days.
  route('POST', '/admin/customers/:id/mode', 'admin:customers', async ({ admin, params, body }) => db.tx(async (t) => {
    const mode = body.mode === 'benefits' ? 'benefits' : 'direct';
    await t.query('UPDATE customers SET mode = $2 WHERE user_id = $1', [params.id, mode]);
    if (mode === 'direct') await t.query(`UPDATE levels SET status = 'ended', ended_at = now(), end_reason = 'mode_changed' WHERE status IN ('pending','active') AND (giver_id = $1 OR receiver_id = $1)`, [params.id]);
    await audit(t, admin, 'customer_mode', 'customer', params.id, { mode });
    return { ok: true };
  }));
  route('POST', '/admin/customers/:id/address', 'admin:customers', async ({ admin, params, body }) => db.tx(async (t) => {
    const lat = Number(body.lat), lng = Number(body.lng);
    if (!(Math.abs(lat) <= 90 && Math.abs(lng) <= 180)) throw bad('pin', 'Bad map position');
    await t.query(`UPDATE customers SET lat = $2, lng = $3, society = $4, flat = $5, area = $6, pincode = $7, landmark = $8, floor = COALESCE($9, floor), has_lift = COALESCE($10, has_lift),
        road = $11, delivery_note = $12 WHERE user_id = $1`,
      [params.id, lat, lng, body.society || null, body.flat || null, body.area || null, body.pincode || null, body.landmark || null, body.floor ?? null, body.hasLift ?? null,
        body.road || null, body.deliveryNote || null]);
    const c = await t.one('SELECT * FROM customers WHERE user_id = $1', [params.id]);
    const plan = await t.one(`SELECT * FROM plans WHERE customer_id = $1 AND status = 'active' AND start_date < '2999-01-01'`, [params.id]);
    let note = 'Address changed.';
    if (plan) {
      const same = (await core.matchPartners(t, c, plan.partner_id))[0];
      if (same) { await t.query('UPDATE plans SET area_id = $2 WHERE id = $1', [plan.id, same.areaId]); note = 'Same partner delivers to the new address.'; }
      else if (body.toPartner) {
        const m = (await core.matchPartners(t, c, body.toPartner))[0];
        if (!m) throw bad('toPartner', 'That partner does not deliver to the new address.');
        const owner = await t.one(`SELECT id FROM partner_members WHERE partner_id = $1 AND role = 'owner'`, [m.partnerId]);
        await t.query('UPDATE plans SET partner_id = $2, area_id = $3, member_id = $4 WHERE id = $1', [plan.id, m.partnerId, m.areaId, owner.id]);
        await t.query(`UPDATE deliveries SET partner_id = $2, member_id = $3 WHERE plan_id = $1 AND status = 'scheduled'`, [plan.id, m.partnerId, owner.id]);
        note = 'Plan moved to the new partner at the same price.';
      } else throw conflict('need_partner', 'The current partner does not deliver to the new address. Choose a partner who does.');
    }
    await audit(t, admin, 'customer_address', 'customer', params.id, { note });
    return { ok: true, note };
  }));
  route('POST', '/admin/customers/:id/pause-days', 'admin:customers', async ({ admin, params, body }) => {
    const n = Math.max(1, Math.min(30, Number(body.days) || 0));
    const r = await db.one(`UPDATE plans SET pause_days_used = GREATEST(0, pause_days_used - $2) WHERE customer_id = $1 AND status = 'active' AND start_date < '2999-01-01' RETURNING id`, [params.id, n]);
    if (!r) throw notFound('No plan running.');
    await audit(db, admin, 'pause_days', 'customer', params.id, { days: n });
    return { ok: true };
  });
  route('POST', '/admin/users/:id/manager', 'admin:managers', async ({ admin, params, body }) => {
    await db.query(`UPDATE users SET manager_id = $2, manager_linked_at = now(), manager_linked_by = 'admin' WHERE id = $1`, [params.id, body.managerId || null]);
    await audit(db, admin, 'link_manager', 'user', params.id, { manager: body.managerId });
    return { ok: true };
  });

  // ---------------------------------------------------------------- disputes
  route('GET', '/admin/disputes', 'admin', async ({ query }) => ({
    disputes: await db.many(`SELECT d.*, u.name AS customer, u.phone AS customer_phone, p.business_name AS partner, dl.bottles, dl.date::text, dl.delivered_at, dl.lat, dl.lng
      FROM disputes d JOIN users u ON u.id = d.customer_id JOIN partners p ON p.id = d.partner_id JOIN deliveries dl ON dl.id = d.delivery_id
      WHERE ($1 = 'all' OR d.status = 'open') ORDER BY d.created_at DESC LIMIT 100`, [query.all ? 'all' : 'open']),
  }));
  route('POST', '/admin/disputes/:id/resolve', 'admin:disputes', async ({ admin, params, body }) => db.tx(async (t) => {
    const dis = await t.one(`SELECT * FROM disputes WHERE id = $1 AND status = 'open' FOR UPDATE`, [params.id]);
    if (!dis) throw conflict('closed', 'Already decided.');
    const d = await t.one('SELECT * FROM deliveries WHERE id = $1', [dis.delivery_id]);
    const verdict = body.verdict === 'partner' ? 'partner_right' : 'customer_right';
    if (verdict === 'customer_right') {
      await core.giveBottleBack(t, d);
      await t.query(`UPDATE deliveries SET status = 'missed' WHERE id = $1`, [d.id]);
      await core.notify(t, dis.customer_id, 'dispute_done', 'The bottle is back in your plan', 'Your plan end date also moved by a day.', {});
    } else {
      await t.query(`UPDATE deliveries SET status = 'delivered' WHERE id = $1`, [d.id]);
      await t.query(`UPDATE wallet_ledger SET available_at = now() WHERE delivery_id = $1`, [d.id]);
      await core.notify(t, dis.customer_id, 'dispute_done', 'We checked your report', 'The delivery was confirmed. Contact JalLink support if this is wrong.', {});
    }
    await t.query(`UPDATE disputes SET status = $2, resolved_by = $3, resolved_at = now() WHERE id = $1`, [dis.id, verdict, admin.id]);
    await audit(t, admin, 'dispute_' + verdict, 'dispute', dis.id);
    return { ok: true };
  }));

  // ---------------------------------------------------------------- money
  route('GET', '/admin/withdrawals', 'admin:money', async ({ query }) => ({
    withdrawals: await db.many(`SELECT w.*, p.business_name, p.code, p.bank_holder, p.bank_last4, p.bank_ifsc FROM withdrawals w JOIN partners p ON p.id = w.partner_id
      WHERE ($1 = 'all' OR w.status = 'requested') ORDER BY w.requested_at DESC LIMIT 100`, [query.all ? 'all' : 'open']),
    payouts: payouts.live() ? 'razorpayx' : 'manual',
  }));
  // Manual payout: admin transfers from the bank and records the UTR. Shows full bank details to finance only.
  route('GET', '/admin/withdrawals/:id/bank', 'admin:money', async ({ admin, params }) => {
    const r = await db.one(`SELECT p.bank_holder, p.bank_account_enc, p.bank_ifsc FROM withdrawals w JOIN partners p ON p.id = w.partner_id WHERE w.id = $1`, [params.id]);
    if (!r) throw notFound();
    await audit(db, admin, 'view_bank', 'withdrawal', params.id);
    return { holder: r.bank_holder, account: L.decrypt(r.bank_account_enc), ifsc: r.bank_ifsc };
  });
  route('POST', '/admin/withdrawals/:id/:action', 'admin:money', async ({ admin, params, body }) => db.tx(async (t) => {
    const w = await t.one(`SELECT * FROM withdrawals WHERE id = $1 AND status = 'requested' FOR UPDATE`, [params.id]);
    if (!w) throw conflict('closed', 'Already handled.');
    const p = await t.one('SELECT owner_id FROM partners WHERE id = $1', [w.partner_id]);
    if (params.action === 'sent') {
      const utr = String(body.utr || '').trim();
      if (utr.length < 6) throw bad('utr', 'Enter the bank transfer reference (UTR).');
      await t.query(`UPDATE withdrawals SET status = 'sent', utr = $2, sent_at = now() WHERE id = $1`, [w.id, utr]);
      await core.notify(t, p.owner_id, 'withdrawal', `${L.rupee(w.amount)} sent to your bank`, `Reference ${utr}.`, {});
    } else if (params.action === 'failed') {
      await t.query(`UPDATE withdrawals SET status = 'failed', note = $2 WHERE id = $1`, [w.id, String(body.note || '') || null]);
      await t.query(`INSERT INTO wallet_ledger(partner_id, amount, kind, ref, available_at) VALUES ($1,$2,'withdrawal_return',$3, now())`, [w.partner_id, w.amount, w.id]);
      await core.notify(t, p.owner_id, 'withdrawal', 'Withdrawal could not be sent', 'The money is back in your wallet. Check your bank details.', {});
    } else throw notFound();
    await audit(t, admin, 'withdrawal_' + params.action, 'withdrawal', w.id, { utr: body.utr });
    return { ok: true };
  }));
  route('GET', '/admin/payments', 'admin:money', async () => ({
    payments: await db.many(`SELECT pay.*, u.name, u.phone, p.business_name FROM payments pay JOIN users u ON u.id = pay.customer_id
      LEFT JOIN plans pl ON pl.id = pay.plan_id LEFT JOIN bulk_orders b ON b.id = pay.bulk_id LEFT JOIN partners p ON p.id = COALESCE(pl.partner_id, b.partner_id)
      WHERE pay.status <> 'created' ORDER BY pay.created_at DESC LIMIT 100`),
  }));

  // ---------------------------------------------------------------- stages and referrals
  route('GET', '/admin/stages', 'admin', async () => ({
    events: await db.many(`SELECT e.*, p.business_name, u.name, u.phone FROM stage_events e JOIN partners p ON p.id = e.partner_id JOIN users u ON u.id = p.owner_id ORDER BY e.status IN ('to_approve','to_pay','to_arrange') DESC, e.created_at DESC LIMIT 100`),
    referrals: await db.many(`SELECT r.*, p.business_name AS referred, rp.business_name AS referrer, u.name AS by_name FROM partner_referrals r JOIN partners p ON p.id = r.referred_partner
      JOIN partners rp ON rp.id = r.referrer_partner JOIN users u ON u.id = r.referrer_user ORDER BY r.created_at DESC LIMIT 100`),
  }));
  route('POST', '/admin/stages/:id/done', 'admin:stages', async ({ admin, params }) => db.tx(async (t) => {
    const e = await t.one(`SELECT * FROM stage_events WHERE id = $1 AND status IN ('to_approve','to_pay','to_arrange') FOR UPDATE`, [params.id]);
    if (!e) throw conflict('closed', 'Already done.');
    // Approved after checking the deliveries: money rewards are paid now, the benefit is arranged.
    if (e.status === 'to_approve') e.status = e.reward > 0 ? 'to_pay' : 'to_arrange';
    const p = await t.one('SELECT owner_id FROM partners WHERE id = $1', [e.partner_id]);
    if (e.status === 'to_pay') {
      await t.query(`INSERT INTO wallet_ledger(partner_id, amount, kind, ref, available_at) VALUES ($1,$2,'stage_bonus',$3, now())`, [e.partner_id, e.reward, e.stage]);
      await core.notify(t, p.owner_id, 'bonus', `${L.rupee(e.reward)} bonus added`, 'It is in your wallet now.', {});
    }
    await t.query(`UPDATE stage_events SET status = $2, done_at = now() WHERE id = $1`, [e.id, e.status === 'to_pay' ? 'paid' : 'arranged']);
    await audit(t, admin, 'stage_' + (e.status === 'to_pay' ? 'paid' : 'arranged'), 'stage_event', e.id);
    return { ok: true };
  }));
  route('POST', '/admin/referrals/:id/pay', 'admin:stages', async ({ admin, params }) => db.tx(async (t) => {
    const s = await core.settings();
    const r = await t.one(`SELECT * FROM partner_referrals WHERE id = $1 AND status = 'qualified' FOR UPDATE`, [params.id]);
    if (!r) throw conflict('closed', 'Not ready to pay.');
    await t.query(`INSERT INTO wallet_ledger(partner_id, amount, kind, ref, available_at) VALUES ($1,$2,'referral_bonus',$3, now())`, [r.referrer_partner, s.referral_bonus_paise, r.id]);
    await t.query(`UPDATE partner_referrals SET status = 'paid', paid_at = now() WHERE id = $1`, [r.id]);
    const p = await t.one('SELECT owner_id FROM partners WHERE id = $1', [r.referrer_partner]);
    await core.notify(t, p.owner_id, 'bonus', `${L.rupee(s.referral_bonus_paise)} referral bonus`, 'Added to your wallet.', {});
    await audit(t, admin, 'referral_paid', 'referral', r.id);
    return { ok: true };
  }));

  // ---------------------------------------------------------------- managers
  route('GET', '/admin/managers', 'admin', async () => ({
    managers: await db.many(`SELECT m.*, (SELECT count(*)::int FROM users u JOIN customers c ON c.user_id = u.id WHERE u.manager_id = m.id) AS customers,
      (SELECT count(*)::int FROM users u JOIN partners p ON p.owner_id = u.id WHERE u.manager_id = m.id) AS partners,
      (SELECT count(*)::int FROM users u WHERE u.manager_id = m.id AND u.manager_linked_at >= date_trunc('month', now())) AS this_month FROM managers m ORDER BY m.name`),
  }));
  route('POST', '/admin/managers', 'admin:managers', async ({ admin, body }) => {
    const name = String(body.name || '').trim();
    if (name.length < 2) throw bad('name', 'Enter a name');
    const m = await db.one(`INSERT INTO managers(name, phone, city, hours) VALUES ($1,$2,$3,$4) RETURNING id`, [name, L.normPhone(body.phone), body.city || 'Surat', body.hours || 'Mon–Sat, 9 AM – 7 PM']);
    await audit(db, admin, 'manager_add', 'manager', m.id, { name });
    return { ok: true, id: m.id };
  });
  route('PUT', '/admin/managers/:id', 'admin:managers', async ({ admin, params, body }) => {
    await db.query('UPDATE managers SET name = COALESCE($2,name), hours = COALESCE($3,hours), active = COALESCE($4,active) WHERE id = $1', [params.id, body.name || null, body.hours || null, body.active ?? null]);
    await audit(db, admin, 'manager_edit', 'manager', params.id, body);
    return { ok: true };
  });
  route('GET', '/admin/managers/:id/users', 'admin', async ({ params }) => ({
    users: await db.many(`SELECT u.name, u.phone, u.manager_linked_at, u.manager_linked_by, EXISTS (SELECT 1 FROM partners p WHERE p.owner_id = u.id) AS partner FROM users u WHERE u.manager_id = $1 ORDER BY u.manager_linked_at DESC`, [params.id]),
  }));

  // ---------------------------------------------------------------- settings
  route('GET', '/admin/settings', 'admin', async () => ({ settings: await db.many('SELECT key, value, label, grp, updated_at FROM settings ORDER BY grp, key') }));
  route('PUT', '/admin/settings', 'admin:settings', async ({ admin, body }) => db.tx(async (t) => {
    const changes = body.changes || {};
    for (const [k, v] of Object.entries(changes)) {
      const cur = await t.one('SELECT value FROM settings WHERE key = $1', [k]);
      if (!cur) throw bad('key', 'Unknown setting ' + k);
      if (typeof cur.value !== typeof v || Array.isArray(cur.value) !== Array.isArray(v)) throw bad('type', `“${k}” has the wrong kind of value.`);
      if (typeof v === 'number' && !(v >= 0)) throw bad('value', `“${k}” must be zero or more.`);
      if (k === 'map_tile_url' && !/^https:\/\/[^\s]+$/.test(v) || k === 'map_tile_url' && !['{z}', '{x}', '{y}'].every((p) => v.includes(p))) throw bad('value', 'The map tile address must start with https:// and contain {z}, {x} and {y}.');
      if (k === 'launched_cities' && !(v.length && v.every((c) => typeof c === 'string' && c.trim().length >= 2 && c.length <= 60))) throw bad('value', 'List at least one city, separated by commas.');
      if (k === 'map_max_zoom' && !(Number.isInteger(v) && v >= 10 && v <= 22)) throw bad('value', 'Map closest zoom must be a whole number from 10 to 22.');
      await t.query('UPDATE settings SET value = $2, updated_at = now(), updated_by = $3 WHERE key = $1', [k, JSON.stringify(v), admin.id]);
      await audit(t, admin, 'setting', 'setting', k, { from: cur.value, to: v });
    }
    core.resetSettings();
    return { ok: true };
  }));

  // ---------------------------------------------------------------- admin users, audit, support
  route('GET', '/admin/admins', 'admin:admins', async () => ({ admins: await db.many('SELECT a.id, a.name, a.phone, a.role, a.active, a.last_seen, m.name AS manager FROM admin_users a LEFT JOIN managers m ON m.id = a.manager_id ORDER BY a.created_at') }));
  route('POST', '/admin/admins', 'admin:admins', async ({ admin, body }) => {
    const role = ['owner', 'operations', 'finance', 'manager'].includes(body.role) ? body.role : 'operations';
    const a = await db.one(`INSERT INTO admin_users(phone, name, role, manager_id) VALUES ($1,$2,$3,$4) RETURNING id`, [L.normPhone(body.phone), String(body.name || '').trim() || 'Admin', role, body.managerId || null]);
    await audit(db, admin, 'admin_add', 'admin', a.id, { role });
    return { ok: true };
  });
  route('PUT', '/admin/admins/:id', 'admin:admins', async ({ admin, params, body }) => {
    if (params.id === admin.id && (body.active === false || (body.role && body.role !== admin.role))) throw bad('self', 'You can’t turn off or change your own access. Ask another owner.');
    await db.query('UPDATE admin_users SET role = COALESCE($2, role), active = COALESCE($3, active), name = COALESCE($4, name) WHERE id = $1', [params.id, body.role || null, body.active ?? null, String(body.name || '').trim() || null]);
    await audit(db, admin, 'admin_edit', 'admin', params.id, body);
    return { ok: true };
  });
  route('GET', '/admin/audit', 'admin:admins', async () => ({ log: await db.many(`SELECT l.*, a.name FROM audit_log l LEFT JOIN admin_users a ON a.id = l.admin_id ORDER BY l.at DESC LIMIT 200`) }));
  route('GET', '/admin/support', 'admin', async () => ({ items: await db.many(`SELECT s.*, u.name, u.phone FROM support_requests s JOIN users u ON u.id = s.user_id ORDER BY s.status, s.created_at DESC LIMIT 100`) }));
  route('POST', '/admin/support/:id/close', 'admin:support', async ({ admin, params }) => {
    await db.query(`UPDATE support_requests SET status = 'closed', closed_at = now() WHERE id = $1`, [params.id]);
    await audit(db, admin, 'support_close', 'support', params.id);
    return { ok: true };
  });
};
