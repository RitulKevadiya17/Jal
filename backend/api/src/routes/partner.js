'use strict';
const L = require('../lib');
const R = require('../rules');
const payouts = require('../services/payouts');
const { bad, notFound, conflict, forbidden } = L;

module.exports = ({ db, route, core }) => {
  const S = () => core.settings();
  const money = (v, name) => { const n = Math.round(Number(v) * 100); if (!(n >= 100 && n <= 100000)) throw bad(name, 'Enter a price between ₹1 and ₹1,000.'); return n; };

  // ---------------------------------------------------------------- setup (step 1: business, step 2: areas + times)
  route('POST', '/partner/setup', 'partner_any', async ({ user, member, body }) => {
    if (member) throw conflict('exists', 'You are already part of a water business.');
    const name = String(body.name || '').trim(), business = String(body.businessName || '').trim();
    if (name.length < 2) throw bad('name', 'Enter your name');
    if (business.length < 2) throw bad('businessName', 'Enter your business name');
    if (!body.agree) throw bad('agree', 'Agree to the JalLink partner rules to continue.');
    const emergency = body.emergencyPhone ? L.normPhone(body.emergencyPhone) : user.phone;
    return db.tx(async (t) => {
      let referredBy = null;
      if (body.referredByPhone) {
        const ref = await t.one(`SELECT m.partner_id, m.user_id FROM partner_members m WHERE m.phone = $1 AND m.status = 'active'`, [L.normPhone(body.referredByPhone)]);
        if (!ref) throw bad('referredByPhone', 'No JalLink partner has this number. Leave it empty if you are not sure.');
        referredBy = ref;
      }
      let managerId = null;
      if (body.managerPhone) {
        const m = await t.one('SELECT id FROM managers WHERE phone = $1 AND active', [L.normPhone(body.managerPhone)]);
        if (!m) throw bad('managerPhone', 'This number is not a JalLink team member.');
        managerId = m.id;
      }
      await t.query(`UPDATE users SET name = $2, emergency_phone = $3, manager_id = COALESCE(manager_id, $4), manager_linked_at = CASE WHEN manager_id IS NULL AND $4::uuid IS NOT NULL THEN now() ELSE manager_linked_at END, manager_linked_by = CASE WHEN manager_id IS NULL AND $4::uuid IS NOT NULL THEN 'user' ELSE manager_linked_by END WHERE id = $1`,
        [user.id, name, emergency, managerId]);
      const seq = await t.one(`SELECT nextval('partner_code_seq') AS n`);
      const p = await t.one(`INSERT INTO partners(code, owner_id, business_name, water_source, rules_agreed_at, referred_by_partner, referred_by_user) VALUES ($1,$2,$3,$4,now(),$5,$6) RETURNING *`,
        ['JL-P' + String(seq.n).padStart(4, '0'), user.id, business, String(body.waterSource || '').trim() || null, referredBy && referredBy.partner_id, referredBy && referredBy.user_id]);
      await t.query(`INSERT INTO partner_members(partner_id, user_id, phone, name, role, status) VALUES ($1,$2,$3,$4,'owner','active')`, [p.id, user.id, user.phone, name]);
      if (referredBy) await t.query(`INSERT INTO partner_referrals(referrer_partner, referrer_user, referred_partner) VALUES ($1,$2,$3)`, [referredBy.partner_id, referredBy.user_id, p.id]);
      return { ok: true, partnerId: p.id, code: p.code };
    });
  });

  route('GET', '/partner/me', 'partner_any', async ({ user, member }) => {
    const s = await S();
    if (!member) return { setup: false, user: { name: user.name, phone: user.phone } };
    const p = await db.one('SELECT * FROM partners WHERE id = $1', [member.partner_id]);
    const areas = await db.many(`SELECT a.*, (SELECT count(*)::int FROM plans pl WHERE pl.area_id = a.id AND pl.status = 'active') AS customers FROM areas a WHERE a.partner_id = $1 AND a.active ORDER BY a.created_at`, [p.id]);
    const manager = user.manager_id ? await db.one('SELECT name, phone, city, hours FROM managers WHERE id = $1', [user.manager_id]) : null;
    const team = await db.one(`SELECT count(*)::int AS n, count(*) FILTER (WHERE EXISTS (SELECT 1 FROM leaves l WHERE l.member_id = m.id AND l.from_date <= $2 AND l.to_date >= $2))::int AS leave FROM partner_members m WHERE m.partner_id = $1 AND m.status <> 'removed'`, [p.id, L.today()]);
    const owner = member.role === 'owner';
    return {
      setup: true, role: member.role, member: { id: member.id, name: member.name, route: member.route_no, onDuty: member.on_duty },
      user: { name: user.name, phone: user.phone, emergencyPhone: user.emergency_phone },
      partner: { id: p.id, code: p.code, name: p.business_name, waterSource: p.water_source, status: p.status, slots: p.slots, accepting: p.accepting, extraDeliveries: p.extra_deliveries,
        stage: p.stage, lifetime: p.lifetime_bottles, bank: p.bank_last4 ? { holder: p.bank_holder, last4: p.bank_last4, ifsc: p.bank_ifsc, verified: !!p.bank_verified_at } : null },
      areas: owner ? areas.map(areaDto) : [], team, manager,
      vehicle: p.vehicle, photo: p.photo, suspendedUntil: p.suspended_until ? L.dstr(p.suspended_until) : null,
      config: { geofenceM: s.geofence_m, platformCharge: s.platform_charge_paise, tomorrowToggle: s.tomorrow_toggle, penalty: s.penalty_paise, explainHours: s.explain_hours, slots: s.delivery_slots, stages: s.stages, referralBonus: s.referral_bonus_paise, referralRule: s.referral_rule, withdrawMin: s.withdraw_min_paise, reportHours: s.report_window_hours, supportPhone: s.support_phone, supportWhatsapp: s.support_whatsapp, upperFrom: s.upper_floor_from, cutoffHour: s.change_cutoff_hour, pauseDays: s.pause_days_per_plan },
    };
  });
  const areaDto = (a) => ({ id: a.id, kind: a.kind, name: a.name, lat: a.center_lat, lng: a.center_lng, radiusKm: a.radius_m ? a.radius_m / 1000 : null, pincode: a.pincode, areaName: a.area_name, priceNormal: a.price_normal, priceUpper: a.price_upper, customers: a.customers || 0 });

  route('PUT', '/partner/profile', 'partner', async ({ user, member, partner, body }) => {
    if (body.name) await db.query('UPDATE users SET name = $2 WHERE id = $1', [user.id, String(body.name).trim()]);
    if (body.name) await db.query('UPDATE partner_members SET name = $2 WHERE id = $1', [member.id, String(body.name).trim()]);
    if (body.emergencyPhone) await db.query('UPDATE users SET emergency_phone = $2 WHERE id = $1', [user.id, L.normPhone(body.emergencyPhone)]);
    if (member.role === 'owner' && (body.businessName || body.waterSource != null))
      await db.query('UPDATE partners SET business_name = COALESCE($2, business_name), water_source = COALESCE($3, water_source) WHERE id = $1', [partner.id, body.businessName || null, body.waterSource ?? null]);
    return { ok: true };
  });

  // Areas: circle (centre + km), pincode, or area name — each with its own two prices.
  async function areaInput(body) {
    const kind = ['circle', 'pincode', 'area'].includes(body.kind) ? body.kind : 'circle';
    const a = { kind, price_normal: money(body.priceNormal, 'priceNormal'), price_upper: money(body.priceUpper, 'priceUpper') };
    if (a.price_upper < a.price_normal) throw bad('priceUpper', 'The upper-floor price can’t be lower than the normal price.');
    if (kind === 'circle') {
      const lat = Number(body.lat), lng = Number(body.lng), km = Number(body.radiusKm);
      if (!(Math.abs(lat) <= 90 && Math.abs(lng) <= 180) || (!lat && !lng)) throw bad('pin', 'Move the map to the centre of the area.');
      if (!(km >= 0.3 && km <= 15)) throw bad('radiusKm', 'Choose a size between 0.3 and 15 km.');
      Object.assign(a, { center_lat: lat, center_lng: lng, radius_m: Math.round(km * 1000), name: String(body.name || '').trim() || 'Circle' });
    } else if (kind === 'pincode') {
      const pin = String(body.pincode || '').trim();
      if (!/^\d{6}$/.test(pin)) throw bad('pincode', 'Enter a 6-digit pincode.');
      Object.assign(a, { pincode: pin, name: 'Pincode ' + pin });
    } else {
      const n = String(body.areaName || '').trim();
      if (n.length < 2) throw bad('areaName', 'Enter the area name.');
      Object.assign(a, { area_name: n, name: n });
    }
    return a;
  }
  route('POST', '/partner/areas', 'owner', async ({ partner, body }) => {
    const a = await areaInput(body);
    const r = await db.one(`INSERT INTO areas(partner_id, kind, name, center_lat, center_lng, radius_m, pincode, area_name, price_normal, price_upper) VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10) RETURNING *`,
      [partner.id, a.kind, a.name, a.center_lat ?? null, a.center_lng ?? null, a.radius_m ?? null, a.pincode ?? null, a.area_name ?? null, a.price_normal, a.price_upper]);
    return { area: areaDto(r) };
  });
  // New prices apply to new plans and renewals; running plans keep theirs (plans store their own price).
  route('PUT', '/partner/areas/:id', 'owner', async ({ partner, params, body }) => {
    const a = await areaInput(body);
    const r = await db.one(`UPDATE areas SET kind = $3, name = $4, center_lat = $5, center_lng = $6, radius_m = $7, pincode = $8, area_name = $9, price_normal = $10, price_upper = $11 WHERE id = $1 AND partner_id = $2 AND active RETURNING *`,
      [params.id, partner.id, a.kind, a.name, a.center_lat ?? null, a.center_lng ?? null, a.radius_m ?? null, a.pincode ?? null, a.area_name ?? null, a.price_normal, a.price_upper]);
    if (!r) throw notFound();
    return { area: areaDto(r) };
  });
  route('DELETE', '/partner/areas/:id', 'owner', async ({ partner, params }) => {
    const n = await db.one(`SELECT count(*)::int AS n FROM plans WHERE area_id = $1 AND status IN ('active','requested')`, [params.id]);
    if (n.n) throw conflict('in_use', `${n.n} customers in this area have a plan. Keep it until their plans end.`);
    await db.query('UPDATE areas SET active = false WHERE id = $1 AND partner_id = $2', [params.id, partner.id]);
    return { ok: true };
  });
  route('PUT', '/partner/settings', 'owner', async ({ partner, body }) => {
    const s = await S();
    if (body.slots) {
      const ok = s.delivery_slots.map((x) => x.code);
      const slots = [...new Set(body.slots)].filter((x) => ok.includes(x));
      if (!slots.length) throw bad('slots', 'Offer at least one delivery time.');
      await db.query('UPDATE partners SET slots = $2 WHERE id = $1', [partner.id, slots]);
    }
    if ('accepting' in body) await db.query('UPDATE partners SET accepting = $2 WHERE id = $1', [partner.id, !!body.accepting]);
    if ('extraDeliveries' in body) await db.query('UPDATE partners SET extra_deliveries = $2 WHERE id = $1', [partner.id, !!body.extraDeliveries]);
    return { ok: true };
  });

  // ---------------------------------------------------------------- duty, today, requests
  route('POST', '/partner/duty', 'partner', async ({ member, body }) => {
    await db.query('UPDATE partner_members SET on_duty = $2 WHERE id = $1', [member.id, !!body.on]);
    return { onDuty: !!body.on };
  });

  route('GET', '/partner/today', 'partner', async ({ member, partner, query }) => {
    const s = await S();
    const date = /^\d{4}-\d{2}-\d{2}$/.test(query.date || '') ? query.date : L.today();
    if (date <= L.addDays(L.today(), 1)) await core.materialize(date);
    const owner = member.role === 'owner';
    const rows = await db.many(`SELECT d.*, u.name AS customer, u.phone, c.flat, c.society, c.road, c.area, c.pincode, c.landmark, c.delivery_note, c.floor, c.has_lift, c.lat AS clat, c.lng AS clng,
        pl.bottles - pl.bottles_used AS plan_left, pl.per_delivery AS usual, m.name AS member_name, dc.bottles AS changed,
        (SELECT row_to_json(x) FROM (SELECT id, reason, status, partner_reply FROM disputes WHERE delivery_id = d.id) x) AS dispute
      FROM deliveries d JOIN users u ON u.id = d.customer_id JOIN customers c ON c.user_id = d.customer_id
      LEFT JOIN plans pl ON pl.id = d.plan_id LEFT JOIN partner_members m ON m.id = d.member_id
      LEFT JOIN day_changes dc ON dc.plan_id = d.plan_id AND dc.date = d.date
      WHERE d.partner_id = $1 AND d.date = $2 AND d.status <> 'cancelled' AND ($3 OR d.member_id = $4)
      ORDER BY d.status = 'delivered', d.slot, c.area, c.society, c.flat`, [partner.id, date, owner, member.id]);
    const stops = rows.map((d) => ({ id: d.id, customer: d.customer, phone: d.phone, address: [d.flat, d.society, d.road, d.area].filter(Boolean).join(', '), landmark: d.landmark, pincode: d.pincode, note: d.delivery_note,
      floor: d.floor, lift: d.has_lift, lat: d.clat, lng: d.clng, bottles: d.bottles, usual: d.usual, changed: d.changed != null, bulk: !!d.bulk_id, extra: d.extra,
      slot: core.slotLabel(s, d.slot), status: d.status, deliveredAt: d.delivered_at, member: d.member_name, memberId: d.member_id, planLeft: d.plan_left, dispute: d.dispute }));
    const w = owner ? await core.wallet(db, partner.id) : null;
    const earned = owner ? await db.one(`SELECT COALESCE(SUM(w.amount),0)::int AS n FROM wallet_ledger w JOIN deliveries d ON d.id = w.delivery_id WHERE w.partner_id = $1 AND d.date = $2`, [partner.id, date]) : null;
    const requests = owner ? (await db.one(`SELECT (SELECT count(*) FROM plans p JOIN payments pay ON pay.plan_id = p.id WHERE p.partner_id = $1 AND p.status = 'requested' AND pay.status = 'held')
      + (SELECT count(*) FROM bulk_orders b JOIN payments pay ON pay.bulk_id = b.id WHERE b.partner_id = $1 AND b.status = 'requested' AND pay.status = 'held') AS n`, [partner.id])).n : 0;
    const total = stops.reduce((a, x) => a + x.bottles, 0), done = stops.filter((x) => x.status === 'delivered').reduce((a, x) => a + x.bottles, 0);
    // A new business waiting for approval sees how many people are already waiting in its areas.
    let waitingNearby = null;
    if (owner && partner.status === 'pending') {
      waitingNearby = 0;
      for (const w of await db.many(`SELECT w.lat, w.lng, w.pincode, w.area, c.floor, c.has_lift FROM waitlist w JOIN customers c ON c.user_id = w.user_id JOIN users u ON u.id = w.user_id WHERE w.notified_at IS NULL AND u.status = 'active' LIMIT 2000`)) {
        if ((await core.matchPartners(db, w, partner.id, true)).length) waitingNearby += 1;
      }
    }
    const est = stops.reduce((a, x) => a + x.bottles * (rows.find((r) => r.id === x.id).price || 0), 0);
    const credited = owner ? await db.one(`SELECT COALESCE(SUM(w.amount),0)::int AS n FROM wallet_ledger w JOIN deliveries d ON d.id = w.delivery_id WHERE w.partner_id = $1 AND d.date = $2 AND w.available_at <= now()`, [partner.id, date]) : null;
    const ops = require('../ops');
    const offToday = await ops.isOff(db, partner.id, L.today()), offTomorrow = await ops.isOff(db, partner.id, L.addDays(L.today(), 1));
    const live = owner ? (await db.one(`SELECT count(*)::int AS n FROM bulk_offers o JOIN bulk_orders b ON b.id = o.bulk_id WHERE o.partner_id = $1 AND o.status = 'open' AND b.status IN ('requested','broadcast')`, [partner.id])).n : 0;
    for (const x of stops) { const r = rows.find((y) => y.id === x.id); x.needsCode = !!(r.code || x.bulk); x.price = r.price; }
    return { date, status: partner.status, onDuty: member.on_duty, role: member.role, stops, waitingNearby,
      days: { today: offToday ? 'off' : 'on', tomorrow: offTomorrow ? 'off' : 'on', todayHow: offToday, tomorrowHow: offTomorrow },
      tiles: owner ? { estimated: est, credited: Number(credited.n), pending: Math.max(0, Number(earned.n) - Number(credited.n)) } : null,
      liveOffers: live, notices: owner ? (await db.one(`SELECT count(*)::int AS n FROM notices WHERE partner_id = $1 AND status = 'open' AND explanation IS NULL`, [partner.id])).n : 0,
      summary: { orders: stops.length, bottles: total, delivered: done, pendingStops: stops.filter((x) => x.status === 'scheduled').length, issues: stops.filter((x) => x.dispute && x.dispute.status === 'open').length },
      money: owner ? { earnedToday: Number(earned.n), checking: w.checking, available: w.available } : null, requests: Number(requests) + Number(live) };
  });

  route('GET', '/partner/requests', 'owner', async ({ partner }) => {
    const s = await S();
    const plans = await db.many(`SELECT p.*, u.name, u.phone, c.flat, c.society, c.area, c.floor, c.has_lift FROM plans p JOIN payments pay ON pay.plan_id = p.id JOIN users u ON u.id = p.customer_id JOIN customers c ON c.user_id = p.customer_id
      WHERE p.partner_id = $1 AND p.status = 'requested' AND pay.status = 'held' ORDER BY p.request_expires_at`, [partner.id]);
    const bulks = await db.many(`SELECT b.*, u.name, u.phone, c.flat, c.society, c.area FROM bulk_orders b JOIN payments pay ON pay.bulk_id = b.id JOIN users u ON u.id = b.customer_id JOIN customers c ON c.user_id = b.customer_id
      WHERE b.partner_id = $1 AND b.status = 'requested' AND pay.status = 'held' ORDER BY b.request_expires_at`, [partner.id]);
    const team = await db.many(`SELECT id, name, route_no FROM partner_members WHERE partner_id = $1 AND status <> 'removed' ORDER BY role DESC, route_no`, [partner.id]);
    return {
      plans: plans.map((p) => ({ id: p.id, type: 'plan', customer: p.name, phone: p.phone, address: [p.flat, p.society, p.area].filter(Boolean).join(', '), floor: p.floor, lift: p.has_lift,
        bottles: p.bottles, schedule: p.schedule, weekdays: p.weekdays, perDelivery: p.per_delivery, slot: core.slotLabel(s, p.slot), price: p.price, total: p.price * p.bottles,
        start: L.dstr(p.start_date), expiresAt: p.request_expires_at })),
      bulk: bulks.map((b) => ({ id: b.id, type: 'bulk', customer: b.name, phone: b.phone, address: [b.flat, b.society, b.area].filter(Boolean).join(', '), bottles: b.bottles, date: L.dstr(b.date), slot: core.slotLabel(s, b.slot), price: b.price, total: b.price * b.bottles, expiresAt: b.request_expires_at })),
      team: team.map((m) => ({ id: m.id, name: m.name, route: m.route_no })),
    };
  });

  route('POST', '/partner/requests/:type/:id/:action', 'owner', async ({ partner, params, body }) => db.tx(async (t) => {
    const { type, id, action } = params;
    if (!['accept', 'decline'].includes(action)) throw notFound();
    if (partner.status !== 'approved') throw conflict('not_approved', 'JalLink has not approved your business yet.');
    if (type === 'plan') {
      const plan = await t.one(`SELECT * FROM plans WHERE id = $1 AND partner_id = $2 AND status = 'requested' FOR UPDATE`, [id, partner.id]);
      if (!plan) throw conflict('gone', 'This request is no longer open.');
      const payment = await t.one(`SELECT * FROM payments WHERE plan_id = $1`, [plan.id]);
      if (action === 'decline') {
        await t.query(`UPDATE plans SET status = 'declined', ended_at = now(), end_reason = 'partner_declined' WHERE id = $1`, [plan.id]);
        await core.releasePayment(t, payment, 'Partner declined');
        await core.notify(t, plan.customer_id, 'declined', `${partner.business_name} couldn’t take your plan`, core.moneyBack() + ' Ask again or choose another partner.', { planId: plan.id });
        return { ok: true };
      }
      let memberId = body.memberId || null;
      if (memberId && !(await t.one(`SELECT id FROM partner_members WHERE id = $1 AND partner_id = $2 AND status <> 'removed'`, [memberId, partner.id]))) throw bad('member', 'Choose someone from your team.');
      if (!memberId) memberId = (await t.one(`SELECT id FROM partner_members WHERE partner_id = $1 AND role = 'owner'`, [partner.id])).id;
      const r = await core.activatePlan(t, plan, memberId);
      await core.notify(t, plan.customer_id, 'accepted', `${partner.business_name} accepted`, `Deliveries start ${L.fmtDate(r.start)}.`, { planId: plan.id }, { sms: true, smsVars: { var1: partner.business_name.slice(0, 30), var2: L.fmtDate(r.start) } });
      return { ok: true, start: r.start };
    }
    if (type === 'bulk') {
      const b = await t.one(`SELECT * FROM bulk_orders WHERE id = $1 AND partner_id = $2 AND status = 'requested' FOR UPDATE`, [id, partner.id]);
      if (!b) throw conflict('gone', 'This request is no longer open.');
      const payment = await t.one(`SELECT * FROM payments WHERE bulk_id = $1`, [b.id]);
      if (action === 'decline') {
        await t.query(`UPDATE bulk_orders SET status = 'declined' WHERE id = $1`, [b.id]);
        await core.releasePayment(t, payment, 'Partner declined');
        await core.notify(t, b.customer_id, 'declined', `${partner.business_name} couldn’t take your bulk order`, core.moneyBack(), { bulkId: b.id });
        return { ok: true };
      }
      await core.capturePayment(t, payment);
      await t.query(`UPDATE bulk_orders SET status = 'accepted' WHERE id = $1`, [b.id]);
      await core.notify(t, b.customer_id, 'accepted', 'Bulk order accepted', `${b.bottles} bottles on ${L.fmtDate(L.dstr(b.date))}.`, { bulkId: b.id });
      return { ok: true };
    }
    throw notFound();
  }));

  // ---------------------------------------------------------------- deliver
  route('POST', '/partner/deliveries/:id/delivered', 'partner', async ({ member, partner, params, body }) => db.tx(async (t) => {
    if (!member.on_duty) throw conflict('off_duty', 'Turn on duty first.');
    const d = await t.one('SELECT * FROM deliveries WHERE id = $1 AND partner_id = $2 FOR UPDATE', [params.id, partner.id]);
    if (!d) throw notFound();
    if (member.role !== 'owner' && d.member_id !== member.id) throw forbidden('This stop is on someone else’s route.');
    if (L.dstr(d.date) !== L.today()) throw conflict('not_today', 'You can only mark today’s stops.');
    const lat = body.lat != null ? Number(body.lat) : null, lng = body.lng != null ? Number(body.lng) : null;
    // Confirm only at the customer's door: the phone's location must be within geofence_m of the pin.
    const s0 = await S();
    const c = await t.one('SELECT c.lat, c.lng FROM customers c WHERE c.user_id = $1', [d.customer_id]);
    const bulk = d.bulk_id ? await t.one('SELECT live, lat, lng, code FROM bulk_orders WHERE id = $1', [d.bulk_id]) : null;
    const pin = bulk && bulk.live && bulk.lat != null ? { lat: bulk.lat, lng: bulk.lng } : c;
    let away = null;
    if (pin && pin.lat != null) {
      if (!(Number.isFinite(lat) && Number.isFinite(lng))) throw conflict('no_location', 'Turn on location so JalLink can see you are at the customer.');
      away = Math.round(L.distanceM(lat, lng, pin.lat, pin.lng));
      if (away > s0.geofence_m) throw conflict('too_far', `You are ${away >= 1000 ? (away / 1000).toFixed(1) + ' km' : away + ' m'} from the customer. Confirm at their door.`);
    }
    if (d.code || (bulk && bulk.code)) {
      if (String(body.code || '').trim() !== String(d.code || bulk.code)) throw bad('code', 'Ask the customer for the 4-digit code in their app.');
    }
    if (Number.isFinite(lat)) await t.query('UPDATE partners SET last_lat = $2, last_lng = $3, last_at = $4 WHERE id = $1', [partner.id, lat, lng, L.clock.now()]);
    await t.query('UPDATE deliveries SET away_m = $2 WHERE id = $1', [d.id, away]);
    if (d.status === 'scheduled') { await core.markDelivered(t, d, member.id, lat, lng); return { ok: true, awayM: away }; }
    if (d.status === 'disputed') {
      // Brought again after "not received": the dispute closes and payment follows the normal 3-hour window.
      const dis = await t.one('SELECT * FROM disputes WHERE delivery_id = $1', [d.id]);
      if (!dis || dis.status !== 'open') throw conflict('closed', 'This report is already closed.');
      const s = await S();
      const until = new Date(L.clock.now().getTime() + s.report_window_hours * 3600e3);
      await t.query(`UPDATE deliveries SET status = 'delivered', delivered_at = $2, delivered_by = $3, lat = $4, lng = $5, report_until = $6 WHERE id = $1`, [d.id, L.clock.now(), member.id, lat, lng, until]);
      await t.query(`UPDATE disputes SET status = 'redelivered', resolved_at = now() WHERE id = $1`, [dis.id]);
      await t.query(`UPDATE wallet_ledger SET available_at = $2 WHERE delivery_id = $1`, [d.id, until]);
      await core.notify(t, d.customer_id, 'redelivered', 'Bottle delivered again', `${partner.business_name} brought it at ${L.fmtTime(L.clock.now())}.`, { deliveryId: d.id }, { sms: true, smsVars: { var1: partner.business_name.slice(0, 30), var2: L.fmtTime(L.clock.now()) } });
      return { ok: true, redelivered: true };
    }
    throw conflict('done', 'This stop is already marked.');
  }));

  route('POST', '/partner/disputes/:id/reply', 'partner', async ({ partner, params, body }) => db.tx(async (t) => {
    const dis = await t.one(`SELECT * FROM disputes WHERE id = $1 AND partner_id = $2 AND status = 'open' FOR UPDATE`, [params.id, partner.id]);
    if (!dis) throw conflict('closed', 'This report is closed.');
    const reply = body.reply === 'did_deliver' ? 'did_deliver' : 'will_deliver';
    await t.query('UPDATE disputes SET partner_reply = $2 WHERE id = $1', [dis.id, reply]);
    await core.notify(t, dis.customer_id, 'dispute_reply', reply === 'will_deliver' ? `${partner.business_name} will bring it today` : `${partner.business_name} says it was delivered`,
      reply === 'will_deliver' ? 'If it doesn’t come today, the bottle goes back to your plan.' : 'JalLink will check and decide. The bottle is on hold until then.', { disputeId: dis.id });
    return { ok: true };
  }));

  // ---------------------------------------------------------------- customers
  route('GET', '/partner/customers', 'owner', async ({ partner }) => {
    const s = await S();
    const rows = await db.many(`SELECT p.id, p.bottles, p.bottles_used, p.schedule, p.weekdays, p.per_delivery, p.price, p.slot, p.valid_till, p.mode, u.name, u.phone, c.flat, c.society, c.area, m.name AS member
      FROM plans p JOIN users u ON u.id = p.customer_id JOIN customers c ON c.user_id = p.customer_id LEFT JOIN partner_members m ON m.id = p.member_id
      WHERE p.partner_id = $1 AND p.status = 'active' AND p.start_date < '2999-01-01' ORDER BY c.area, c.society, c.flat`, [partner.id]);
    const bulk = await db.many(`SELECT b.id, b.bottles, b.date::text, b.slot, u.name, u.phone FROM bulk_orders b JOIN users u ON u.id = b.customer_id WHERE b.partner_id = $1 AND b.status = 'accepted' ORDER BY b.date`, [partner.id]);
    return {
      plans: rows.map((r) => ({ id: r.id, name: r.name, phone: r.phone, address: [r.flat, r.society, r.area].filter(Boolean).join(', '), bottles: r.bottles, left: r.bottles - r.bottles_used,
        schedule: r.schedule, weekdays: r.weekdays, perDelivery: r.per_delivery, price: r.price, slot: core.slotLabel(s, r.slot), validTill: L.dstr(r.valid_till), member: r.member,
        endingSoon: r.bottles - r.bottles_used <= 3 })),
      bulk: bulk.map((b) => ({ ...b, slot: core.slotLabel(s, b.slot) })),
    };
  });
  route('PUT', '/partner/customers/:planId/member', 'owner', async ({ partner, params, body }) => {
    const m = await db.one(`SELECT id FROM partner_members WHERE id = $1 AND partner_id = $2 AND status <> 'removed'`, [body.memberId, partner.id]);
    if (!m) throw bad('member', 'Choose someone from your team.');
    await db.query(`UPDATE plans SET member_id = $3 WHERE id = $1 AND partner_id = $2`, [params.planId, partner.id, m.id]);
    await db.query(`UPDATE deliveries SET member_id = $2 WHERE plan_id = $1 AND status = 'scheduled' AND date > $3`, [params.planId, m.id, L.today()]);
    return { ok: true };
  });

  // ---------------------------------------------------------------- team and leave
  route('GET', '/partner/team', 'owner', async ({ partner }) => {
    const today = L.today();
    const rows = await db.many(`SELECT m.*, (SELECT row_to_json(l) FROM (SELECT l.id, l.from_date::text, l.to_date::text, cm.name AS cover FROM leaves l LEFT JOIN partner_members cm ON cm.id = l.cover_member_id
        WHERE l.member_id = m.id AND l.to_date >= $2 ORDER BY l.from_date LIMIT 1) l) AS leave,
      (SELECT COALESCE(SUM(bottles),0)::int FROM deliveries d WHERE d.member_id = m.id AND d.date = $2 AND d.status <> 'cancelled') AS today_total,
      (SELECT COALESCE(SUM(bottles),0)::int FROM deliveries d WHERE d.member_id = m.id AND d.date = $2 AND d.status = 'delivered') AS today_done
      FROM partner_members m WHERE m.partner_id = $1 AND m.status <> 'removed' ORDER BY m.role DESC, m.route_no`, [partner.id, today]);
    return { team: rows.map((m) => ({ id: m.id, name: m.name, phone: m.phone, role: m.role, route: m.route_no, status: m.status, onDuty: m.on_duty, leave: m.leave, today: { total: m.today_total, done: m.today_done } })) };
  });
  route('POST', '/partner/team', 'owner', async ({ partner, body }) => {
    const phone = L.normPhone(body.phone);
    const name = String(body.name || '').trim();
    if (name.length < 2) throw bad('name', 'Enter their name');
    const busy = await db.one(`SELECT 1 FROM partner_members WHERE phone = $1 AND status <> 'removed'`, [phone]);
    if (busy) throw conflict('taken', 'This number is already in a water business team.');
    const u = await db.one('SELECT id FROM users WHERE phone = $1', [phone]);
    const route_no = Number(body.route) || ((await db.one(`SELECT COALESCE(MAX(route_no),0)::int + 1 AS n FROM partner_members WHERE partner_id = $1 AND status <> 'removed'`, [partner.id])).n);
    await db.query(`INSERT INTO partner_members(partner_id, phone, name, role, route_no, status) VALUES ($1,$2,$3,'member',$4,'invited')`, [partner.id, phone, name, route_no]);
    if (u) await core.notify(db, u.id, 'team_invite', `${partner.business_name} added you to their team`, 'Log in with “I deliver water” to see your stops.', {});
    return { ok: true };
  });
  route('DELETE', '/partner/team/:id', 'owner', async ({ partner, params }) => db.tx(async (t) => {
    const m = await t.one(`SELECT * FROM partner_members WHERE id = $1 AND partner_id = $2 AND role = 'member'`, [params.id, partner.id]);
    if (!m) throw notFound();
    const owner = await t.one(`SELECT id FROM partner_members WHERE partner_id = $1 AND role = 'owner'`, [partner.id]);
    await t.query(`UPDATE plans SET member_id = $2 WHERE member_id = $1`, [m.id, owner.id]);
    await t.query(`UPDATE deliveries SET member_id = $2 WHERE member_id = $1 AND status = 'scheduled'`, [m.id, owner.id]);
    await t.query(`UPDATE partner_members SET status = 'removed', on_duty = false WHERE id = $1`, [m.id]);
    return { ok: true };
  }));
  // Leave: stops for those days go to the cover person (or the owner); they come back automatically after.
  route('POST', '/partner/leave', 'owner', async ({ partner, body }) => db.tx(async (t) => {
    const m = await t.one(`SELECT * FROM partner_members WHERE id = $1 AND partner_id = $2 AND status <> 'removed'`, [body.memberId, partner.id]);
    if (!m) throw bad('member', 'Choose someone from your team.');
    const from = String(body.from || ''), to = String(body.to || '');
    if (!(from >= L.today() && to >= from && L.daysBetween(from, to) <= 60)) throw bad('dates', 'Choose leave dates from today, up to 60 days.');
    let cover = null;
    if (body.coverMemberId) {
      cover = await t.one(`SELECT id FROM partner_members WHERE id = $1 AND partner_id = $2 AND status <> 'removed' AND id <> $3`, [body.coverMemberId, partner.id, m.id]);
      if (!cover) throw bad('cover', 'Choose who takes the stops.');
    }
    const owner = await t.one(`SELECT id FROM partner_members WHERE partner_id = $1 AND role = 'owner'`, [partner.id]);
    await t.query('INSERT INTO leaves(partner_id, member_id, cover_member_id, from_date, to_date) VALUES ($1,$2,$3,$4,$5)', [partner.id, m.id, cover && cover.id, from, to]);
    const moved = await t.many(`UPDATE deliveries SET member_id = $2 WHERE member_id = $1 AND status = 'scheduled' AND date BETWEEN $3 AND $4 RETURNING id`, [m.id, (cover || owner).id, from, to]);
    return { ok: true, moved: moved.length };
  }));
  route('DELETE', '/partner/leave/:id', 'owner', async ({ partner, params }) => {
    const l = await db.one('DELETE FROM leaves WHERE id = $1 AND partner_id = $2 RETURNING *', [params.id, partner.id]);
    if (!l) throw notFound();
    await db.query(`UPDATE deliveries d SET member_id = $1 FROM plans p WHERE p.id = d.plan_id AND p.member_id = $1 AND d.status = 'scheduled' AND d.date >= $2`, [l.member_id, L.today()]);
    return { ok: true };
  });

  // ---------------------------------------------------------------- wallet
  route('GET', '/partner/wallet', 'owner', async ({ partner }) => {
    const w = await core.wallet(db, partner.id);
    const withdrawals = await db.many('SELECT id, amount, status, utr, requested_at, sent_at FROM withdrawals WHERE partner_id = $1 ORDER BY requested_at DESC LIMIT 30', [partner.id]);
    const bonuses = await db.many(`SELECT kind, amount, ref, created_at FROM wallet_ledger WHERE partner_id = $1 AND kind IN ('stage_bonus','referral_bonus') ORDER BY created_at DESC`, [partner.id]);
    const days = await db.many(`SELECT d.date::text, SUM(w.amount)::int AS amount, SUM(d.bottles)::int AS bottles FROM wallet_ledger w JOIN deliveries d ON d.id = w.delivery_id
      WHERE w.partner_id = $1 AND d.date >= $2 GROUP BY d.date ORDER BY d.date DESC`, [partner.id, L.addDays(L.today(), -13)]);
    const p = await db.one('SELECT bank_holder, bank_last4, bank_ifsc, bank_verified_at FROM partners WHERE id = $1', [partner.id]);
    const s = await S();
    return { ...w, withdrawals, bonuses, days, bank: p.bank_last4 ? { holder: p.bank_holder, last4: p.bank_last4, ifsc: p.bank_ifsc, verified: !!p.bank_verified_at } : null,
      withdrawMin: s.withdraw_min_paise, payouts: payouts.live() ? 'razorpayx' : 'manual' };
  });
  route('GET', '/partner/earnings', 'owner', async ({ partner, query }) => {
    const date = /^\d{4}-\d{2}-\d{2}$/.test(query.date || '') ? query.date : L.today();
    const rows = await db.many(`SELECT m.name, m.role, d.extra, SUM(d.bottles)::int AS bottles, SUM(w.amount)::int AS amount,
        COUNT(*) FILTER (WHERE d.plan_id IS NOT NULL AND pl.member_id <> w.member_id)::int AS covering
      FROM wallet_ledger w JOIN deliveries d ON d.id = w.delivery_id LEFT JOIN partner_members m ON m.id = w.member_id LEFT JOIN plans pl ON pl.id = d.plan_id
      WHERE w.partner_id = $1 AND d.date = $2 GROUP BY m.name, m.role, d.extra ORDER BY m.role DESC, m.name`, [partner.id, date]);
    return { date, rows, total: rows.reduce((a, r) => a + r.amount, 0), bottles: rows.reduce((a, r) => a + r.bottles, 0) };
  });
  route('POST', '/partner/bank/otp', 'owner', async ({ user }) => require('../services/otp')(db).issue(user.phone, 'bank'));
  route('PUT', '/partner/bank', 'owner', async ({ user, partner, body }) => {
    const holder = String(body.holder || '').trim(), account = String(body.account || '').replace(/\s/g, ''), ifsc = String(body.ifsc || '').trim().toUpperCase(), pan = String(body.pan || '').trim().toUpperCase();
    if (holder.length < 3) throw bad('holder', 'Enter the account holder’s name as in the bank.');
    if (!/^\d{9,18}$/.test(account)) throw bad('account', 'Enter a valid account number.');
    if (!/^[A-Z]{4}0[A-Z0-9]{6}$/.test(ifsc)) throw bad('ifsc', 'Enter a valid IFSC code.');
    if (!/^[A-Z]{5}\d{4}[A-Z]$/.test(pan)) throw bad('pan', 'Enter a valid PAN.');
    // A code by SMS to the owner's phone first; a change of an existing account waits for JalLink.
    await require('../services/otp')(db).check(user.phone, body.code, 'bank');
    if (partner.bank_last4) {
      await db.query(`UPDATE bank_changes SET status = 'rejected', decided_at = now() WHERE partner_id = $1 AND status = 'requested'`, [partner.id]);
      await db.query(`INSERT INTO bank_changes(partner_id, holder, account_enc, last4, ifsc, pan_enc) VALUES ($1,$2,$3,$4,$5,$6)`,
        [partner.id, holder, L.encrypt(account), account.slice(-4), ifsc, L.encrypt(pan)]);
      return { ok: true, pending: true, last4: account.slice(-4) };
    }
    const ref = await payouts.fundAccount({ name: holder, phone: user.phone, account, ifsc, partnerCode: partner.code });
    await db.query(`UPDATE partners SET bank_holder = $2, bank_account_enc = $3, bank_last4 = $4, bank_ifsc = $5, pan_enc = $6, payout_ref = $7, bank_verified_at = now() WHERE id = $1`,
      [partner.id, holder, L.encrypt(account), account.slice(-4), ifsc, L.encrypt(pan), ref]);
    return { ok: true, last4: account.slice(-4) };
  });
  route('POST', '/partner/withdraw', 'owner', async ({ partner, body }) => db.tx(async (t) => {
    const s = await S();
    await t.query('SELECT id FROM partners WHERE id = $1 FOR UPDATE', [partner.id]);
    const p = await t.one('SELECT * FROM partners WHERE id = $1', [partner.id]);
    if (!p.bank_last4) throw conflict('no_bank', 'Add your bank account first.');
    const amount = L.toPaise(body.amount);
    if (amount < s.withdraw_min_paise) throw bad('amount', `The minimum is ${L.rupee(s.withdraw_min_paise)}.`);
    const w = await core.wallet(t, partner.id);
    if (amount > w.available) throw bad('amount', `You can withdraw up to ${L.rupee(w.available)} now.`);
    const todayStart = L.istTime(L.today(), 0);
    const n = await t.one(`SELECT count(*)::int AS n FROM withdrawals WHERE partner_id = $1 AND requested_at >= $2 AND status <> 'failed'`, [partner.id, todayStart]);
    if (n.n >= s.withdraw_per_day) throw conflict('limit', 'You can withdraw once a day. Try again tomorrow.');
    const wd = await t.one(`INSERT INTO withdrawals(partner_id, amount, status, requested_at) VALUES ($1,$2,'requested',$3) RETURNING *`, [partner.id, amount, L.clock.now()]);
    await t.query(`INSERT INTO wallet_ledger(partner_id, amount, kind, ref, available_at) VALUES ($1,$2,'withdrawal',$3, now())`, [partner.id, -amount, wd.id]);
    if (payouts.live()) {
      const r = await payouts.pay(p.payout_ref, amount, wd.id);
      await t.query('UPDATE withdrawals SET status = $2, gateway_ref = $3, utr = $4, sent_at = CASE WHEN $2 = $5 THEN now() END WHERE id = $1', [wd.id, r.status, r.ref, r.utr || null, 'sent']);
    }
    return { ok: true, id: wd.id };
  }));

  // ---------------------------------------------------------------- stage and referrals
  route('GET', '/partner/stage', 'partner', async ({ partner }) => {
    const s = await S();
    const p = await db.one('SELECT lifetime_bottles, stage FROM partners WHERE id = $1', [partner.id]);
    const events = await db.many('SELECT id, stage, reward, status, seen, created_at FROM stage_events WHERE partner_id = $1 ORDER BY created_at', [partner.id]);
    const next = [...s.stages].sort((a, b) => a.from - b.from).find((x) => x.from > p.lifetime_bottles) || null;
    return { lifetime: p.lifetime_bottles, stage: p.stage, stages: s.stages, next, toNext: next ? next.from - p.lifetime_bottles : 0, events };
  });
  route('POST', '/partner/stage/seen', 'partner', async ({ partner }) => { await db.query('UPDATE stage_events SET seen = true WHERE partner_id = $1', [partner.id]); return { ok: true }; });
  route('GET', '/partner/referrals', 'partner', async ({ partner }) => {
    const s = await S();
    const rows = await db.many(`SELECT r.*, p.business_name, p.approved_at, u.name AS by_name,
        (SELECT count(*)::int FROM (SELECT d.date FROM deliveries d WHERE d.partner_id = r.referred_partner AND d.status = 'delivered'
          AND d.date <= COALESCE(p.approved_at::date, now()::date) + ($2::int - 1) GROUP BY d.date HAVING SUM(d.bottles) >= $3) x) AS good_days
      FROM partner_referrals r JOIN partners p ON p.id = r.referred_partner JOIN users u ON u.id = r.referrer_user WHERE r.referrer_partner = $1 ORDER BY r.created_at DESC`,
      [partner.id, s.referral_rule.within, s.referral_rule.min_bottles]);
    return { rule: s.referral_rule, bonus: s.referral_bonus_paise, referrals: rows.map((r) => ({ id: r.id, name: r.business_name, by: r.by_name, status: r.status, goodDays: r.good_days,
      daysLeft: r.approved_at ? Math.max(0, s.referral_rule.within - L.daysBetween(L.dstr(r.approved_at), L.today())) : null, approved: !!r.approved_at })) };
  });
};
