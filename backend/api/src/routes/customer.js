'use strict';
const L = require('../lib');
const R = require('../rules');
const pay = require('../services/payments');
const geo = require('../services/geo');
const { bad, notFound, conflict, forbidden } = L;

module.exports = ({ db, route, core }) => {
  const S = () => core.settings();

  // ---------------------------------------------------------------- shared views
  const currentPlan = (t, uid) => t.one(`SELECT * FROM plans WHERE customer_id = $1 AND status = 'active' AND start_date < '2999-01-01' ORDER BY start_date LIMIT 1`, [uid]);
  const queuedPlan = (t, uid) => t.one(`SELECT * FROM plans WHERE customer_id = $1 AND status = 'active' AND start_date = '2999-01-01' LIMIT 1`, [uid]);
  const pendingRequest = (t, uid) => t.one(`SELECT p.*, pay.status AS pay_status, pay.id AS payment_id, pay.amount, pay.gateway AS pay_gateway, pay.gateway_order AS pay_order FROM plans p JOIN payments pay ON pay.plan_id = p.id
    WHERE p.customer_id = $1 AND p.status = 'requested' ORDER BY p.created_at DESC LIMIT 1`, [uid]);

  async function partnerCard(t, partnerId) {
    const S0 = await S();
    const p = await t.one(`SELECT p.id, p.business_name AS name, p.code, u.name AS owner, u.phone, p.slots FROM partners p JOIN users u ON u.id = p.owner_id WHERE p.id = $1`, [partnerId]);
    if (!p) return null;
    return { ...p, owner: p.owner ? String(p.owner).trim().split(/\s+/)[0] : null, slots: (p.slots || []).map((c) => ({ code: c, label: core.slotLabel(S0, c) })) };
  }
  async function planDto(t, p0, customer) {
    if (!p0) return null;
    const s = await S();
    const p = core.pdates(p0);
    const { changes, pauses } = await core.planExtras(t, p.id);
    const today = L.today();
    const dels = await t.many(`SELECT id, date::text, bottles, status, delivered_at, report_until FROM deliveries WHERE plan_id = $1 AND date >= $2 ORDER BY date`, [p.id, L.addDays(today, -7)]);
    const reserved = dels.filter((d) => d.status === 'scheduled' && d.date >= today).reduce((a, d) => a + d.bottles, 0);
    const future = core.project(p, changes, pauses, today, 0);
    const week = [];
    for (let i = -2; i < 12; i++) {
      const date = L.addDays(today, i);
      const del = dels.find((d) => d.date === date);
      const ch = changes.find((c) => c.date === date);
      const proj = future.find((f) => f.date === date);
      const paused = R.pausedOn(pauses, date);
      week.push({ date, bottles: del ? del.bottles : (proj ? proj.bottles : 0), usual: R.isScheduleDay(p, date) ? p.per_delivery : 0,
        status: del ? del.status : (paused ? 'paused' : ch && ch.bottles === 0 ? 'skipped' : proj ? 'planned' : 'none'),
        changed: !!ch, locked: i <= 0 || await core.lockedFor(date) });
    }
    const free = await core.freeBalance(t, p.customer_id);
    const est = R.bill({ bottles: p.bottles, price: p.price, fee: s.plan_fee_paise });
    const estFree = R.bill({ bottles: p.bottles, price: p.price, fee: s.plan_fee_paise, free, freeValue: s.free_bottle_value_paise });
    const partner = await partnerCard(t, p.partner_id);
    const last = future.length ? future[future.length - 1].date : null;
    return { id: p.id, status: p.status, partner, slot: { code: p.slot, label: core.slotLabel(s, p.slot) }, price: p.price, mode: p.mode,
      bottles: p.bottles, used: p.bottles_used, left: p.bottles - p.bottles_used, schedule: p.schedule, weekdays: p.weekdays, perDelivery: p.per_delivery,
      startDate: p.start_date, validTill: p.valid_till, validDays: p.valid_days, pauseDaysUsed: p.pause_days_used, pauseDaysLeft: s.pause_days_per_plan - p.pause_days_used,
      projectedEnd: last, runsOutEarly: !!last && last < p.valid_till && (p.bottles - p.bottles_used) <= 3, renews: p.renews,
      nextPlan: est, nextPlanWithFree: free > 0 ? estFree : null, week, cutoffHour: s.change_cutoff_hour };
  }
  async function config() {
    const s = await S();
    return { slots: s.delivery_slots, planLengths: s.plan_lengths, fee: s.plan_fee_paise, bulkFee: s.bulk_fee_paise, bulkMin: s.bulk_min_bottles,
      benefitsPct: s.benefits_extra_pct, levelPct: s.level_pct, extraValidDays: s.extra_valid_days, pauseDays: s.pause_days_per_plan,
      cutoffHour: s.change_cutoff_hour, upperFrom: s.upper_floor_from, levelsGive: s.levels_give, levelsReceive: s.levels_receive,
      reportHours: s.report_window_hours, supportPhone: s.support_phone, supportWhatsapp: s.support_whatsapp, supportEmail: s.support_email, city: s.city, payments: pay.live() ? 'razorpay' : 'test',
      freeValue: s.free_bottle_value_paise, refMax: s.customer_ref_max, liveOwnMinutes: s.live_own_minutes, autopayNoticeDays: s.autopay_notice_days };
  }

  // ---------------------------------------------------------------- home
  route('GET', '/me', 'customer', async ({ user, customer }) => {
    const plan = await currentPlan(db, user.id);
    const queued = await queuedPlan(db, user.id);
    const req = await pendingRequest(db, user.id);
    const today = L.today();
    const recent = await db.one(`SELECT d.id, d.bottles, d.delivered_at, d.report_until, d.status, (SELECT status FROM disputes WHERE delivery_id = d.id) AS dispute
      FROM deliveries d WHERE d.customer_id = $1 AND d.date = $2 AND d.status IN ('delivered','disputed') ORDER BY d.delivered_at DESC LIMIT 1`, [user.id, today]);
    const manager = user.manager_id ? await db.one('SELECT name, phone, city, hours FROM managers WHERE id = $1', [user.manager_id]) : null;
    const unread = await db.one('SELECT count(*)::int AS n FROM notifications WHERE user_id = $1 AND read_at IS NULL', [user.id]);
    const live = await db.one(`SELECT id FROM bulk_orders WHERE customer_id = $1 AND live AND status IN ('requested','broadcast','accepted') ORDER BY created_at DESC LIMIT 1`, [user.id]);
    let request = null;
    if (req) {
      const exp = await db.one('SELECT request_expires_at FROM plans WHERE id = $1', [req.id]);
      request = { id: req.id, partner: await partnerCard(db, req.partner_id), amount: req.amount, paymentId: req.payment_id, payment: { id: req.payment_id, amount: req.amount, gateway: req.pay_gateway, order: req.pay_order, keyId: req.pay_gateway === 'razorpay' ? pay.keyId() : null }, paid: req.pay_status === 'held', expiresAt: exp.request_expires_at, createdAt: req.created_at };
    }
    const lastEnded = !plan && !req ? await db.one(`SELECT p.id, p.status, p.end_reason, p.partner_id FROM plans p WHERE p.customer_id = $1 AND p.status IN ('declined','expired') AND p.created_at > now() - interval '2 days' ORDER BY created_at DESC LIMIT 1`, [user.id]) : null;
    return {
      user: { id: user.id, name: user.name, phone: user.phone, email: user.email, emergencyPhone: user.emergency_phone },
      address: customer.lat != null ? { lat: customer.lat, lng: customer.lng, society: customer.society, flat: customer.flat, road: customer.road, landmark: customer.landmark, area: customer.area, city: customer.city, pincode: customer.pincode, floor: customer.floor, hasLift: customer.has_lift, deliveryNote: customer.delivery_note } : null,
      mode: 'direct', freeBottles: await core.freeBalance(db, user.id), manager, notify: customer.notify, lang: user.lang || null,
      autopay: { on: customer.autopay_on, useFree: customer.autopay_free }, liveOrderId: live ? live.id : null,
      plan: await planDto(db, plan, customer), queued: queued ? { id: queued.id, bottles: queued.bottles } : null, request,
      lastDeclined: lastEnded ? { planId: lastEnded.id, status: lastEnded.status, partner: await partnerCard(db, lastEnded.partner_id) } : null,
      today: recent ? { id: recent.id, bottles: recent.bottles, deliveredAt: recent.delivered_at, reportUntil: recent.report_until, canReport: recent.status === 'delivered' && new Date(recent.report_until) > L.clock.now(), dispute: recent.dispute } : null,
      unread: unread.n, levelsWaiting: 0, config: await config(),
    };
  });

  route('PUT', '/me/profile', 'user', async ({ user, body }) => {
    const name = body.name != null ? String(body.name).trim().slice(0, 80) : user.name;
    if (body.name != null && name.length < 2) throw bad('name', 'Enter your name');
    const emergency = body.emergencyPhone ? L.normPhone(body.emergencyPhone) : user.emergency_phone;
    const email = body.email != null ? (String(body.email).trim() || null) : user.email;
    if (email && !/^\S+@\S+\.\S+$/.test(email)) throw bad('email', 'Enter a valid email');
    await db.query('UPDATE users SET name = $2, emergency_phone = $3, email = $4 WHERE id = $1', [user.id, name, emergency, email]);
    return { ok: true };
  });

  // One address. While a plan runs, only the details (flat, landmark, floor, note) can change; moving
  // goes through support. Area and pincode decide which partners can serve the customer (with the
  // map pin), so a new address needs both.
  route('PUT', '/me/address', 'customer', async ({ user, customer, body }) => {
    const s = await S();
    const plan = await currentPlan(db, user.id) || await pendingRequest(db, user.id);
    const lat = Number(body.lat), lng = Number(body.lng);
    const moving = body.lat != null && (customer.lat == null || L.distanceM(customer.lat, customer.lng, lat, lng) > 150);
    if (moving && plan && plan.status === 'requested') throw conflict('request_open', 'Wait for the partner to answer your request, or cancel it, before moving.');
    if (body.lat != null && !(Math.abs(lat) <= 90 && Math.abs(lng) <= 180)) throw bad('pin', 'Bad map position');
    if (moving && customer.lat != null && (body.area === undefined || body.pincode === undefined)) throw bad('area', 'Choose the area and pincode of the new address.');
    const text = (v, max) => (v == null ? null : String(v).replace(/\s+/g, ' ').trim().slice(0, max) || null);
    const flat = text(body.flat ?? customer.flat, 40);
    if (!flat) throw bad('flat', 'Enter your flat or house number');
    const floor = Math.max(0, Math.min(60, Number(body.floor ?? customer.floor) || 0));
    // Locality (society, road, area, pincode): free to change when no plan runs.
    const canPlace = moving || !plan || customer.area == null;
    const pick = (key, col, max) => (canPlace && body[key] !== undefined ? text(body[key], max) : customer[col]);
    const society = pick('society', 'society', 80), road = pick('road', 'road', 80), area = pick('area', 'area', 60);
    const pincode = canPlace && body.pincode !== undefined ? String(body.pincode ?? '').replace(/\s/g, '') || null : customer.pincode;
    if (pincode && !/^[1-9]\d{5}$/.test(pincode)) throw bad('pincode', 'Enter a 6-digit pincode');
    if (canPlace && (moving || body.area !== undefined || body.pincode !== undefined)) {
      if (!area || area.length < 2) throw bad('area', 'Choose your area');
      if (!pincode) throw bad('pincode', 'Enter a 6-digit pincode');
    }
    const city = canPlace && body.city ? text(body.city, 60) : (customer.city || s.city);
    await db.query(`UPDATE customers SET lat = $2, lng = $3, society = $4, flat = $5, landmark = $6, area = $7, city = $8, pincode = $9, floor = $10, has_lift = $11,
        road = $12, delivery_note = $13 WHERE user_id = $1`,
      [user.id, moving ? lat : customer.lat ?? lat, moving ? lng : customer.lng ?? lng, society, flat,
        body.landmark !== undefined ? text(body.landmark, 80) : customer.landmark, area, city, pincode, floor,
        body.hasLift != null ? !!body.hasLift : customer.has_lift, road,
        body.deliveryNote !== undefined ? text(body.deliveryNote, 120) : customer.delivery_note]);
    if (body.name) await db.query('UPDATE users SET name = $2 WHERE id = $1', [user.id, String(body.name).trim().slice(0, 80)]);
    if (body.managerPhone) await linkManager(user, body.managerPhone);
    // Moved with a plan running: the partner who serves the new pin takes over from tomorrow. The plan
    // keeps its price (prepaid); the remaining bottles carry over.
    let moved = null;
    if (moving && plan && plan.status === 'active') moved = await db.tx(async (t) => movePlan(t, user, plan));
    return { ok: true, moved };
  });

  async function movePlan(t, user, plan) {
    const c = await t.one('SELECT * FROM customers WHERE user_id = $1', [user.id]);
    const m = (await core.matchPartners(t, c)).filter((x) => x.accepting !== false)[0] || (await core.matchPartners(t, c))[0];
    if (!m) {
      await t.query(`INSERT INTO support_requests(user_id, kind, message, category) VALUES ($1, 'move_address', 'Moved to an area with no partner yet. Assign a partner.', 'Address')`, [user.id]);
      return { partner: null, pending: true };
    }
    if (m.partnerId === plan.partner_id) {
      await t.query('UPDATE plans SET area_id = $2 WHERE id = $1', [plan.id, m.areaId]);
      return { partner: m.name, same: true };
    }
    const owner = await t.one(`SELECT id FROM partner_members WHERE partner_id = $1 AND role = 'owner'`, [m.partnerId]);
    await t.query('UPDATE plans SET partner_id = $2, area_id = $3, member_id = $4 WHERE id = $1', [plan.id, m.partnerId, m.areaId, owner.id]);
    await t.query(`UPDATE deliveries SET partner_id = $2, member_id = $3 WHERE plan_id = $1 AND status = 'scheduled' AND date > $4`, [plan.id, m.partnerId, owner.id, L.today()]);
    await core.tellPartner(t, plan, 'A customer moved away', 'Their deliveries go to another partner from tomorrow.');
    await core.tellPartner(t, { ...plan, partner_id: m.partnerId }, 'A customer moved to your area', `${user.name || 'A customer'} now gets their plan from you, from tomorrow.`);
    return { partner: m.name };
  }
  // Before saving a new pin: who would deliver there, and which JalLink manager looks after it.
  route('GET', '/geo/move-preview', 'customer', async ({ customer, query }) => {
    const lat = Number(query.lat), lng = Number(query.lng);
    const m = (await core.matchPartners(db, { ...customer, lat, lng, pincode: query.pincode || customer.pincode, area: query.area || customer.area }))[0];
    return { partner: m ? { id: m.partnerId, name: m.name, price: m.price } : null };
  });

  async function linkManager(user, phone) {
    if (user.manager_id) throw conflict('manager_set', 'A manager is already linked. Contact JalLink support to change it.');
    const m = await db.one('SELECT id, name FROM managers WHERE phone = $1 AND active', [L.normPhone(phone)]);
    if (!m) throw bad('not_manager', 'This number is not a JalLink team member.');
    await db.query(`UPDATE users SET manager_id = $2, manager_linked_at = now(), manager_linked_by = 'user' WHERE id = $1`, [user.id, m.id]);
    return m;
  }
  route('POST', '/me/manager', 'user', async ({ user, body }) => { const m = await linkManager(user, body.phone); return { ok: true, name: m.name }; });

  // ---------------------------------------------------------------- map
  // What is at a map pin: the address, landmarks around it ("Beside Tulsi Residency"), buildings
  // nearby to pick from when the pin is on the neighbour's, how many partners deliver there, and
  // whether JalLink runs in that city at all (elsewhere the app offers the waitlist).
  route('GET', '/geo/reverse', 'user', async ({ query }) => {
    const lat = Number(query.lat), lng = Number(query.lng);
    if (!(Math.abs(lat) <= 90 && Math.abs(lng) <= 180) || (lat === 0 && lng === 0)) throw bad('pin', 'Bad map position');
    const empty = { society: '', road: '', area: '', city: '', pincode: '', label: '', premises: [], areas: [] };
    const a = await geo.reverseGeocode(lat, lng).catch((e) => { console.error('reverse geocode', e.message); return empty; });
    const [near, buildings] = await Promise.all([
      Array.isArray(a.landmarks) && a.landmarks.length ? a.landmarks : geo.landmarks(lat, lng).then((l) => l.map((x) => `Near ${x.name}`)),
      geo.buildings(lat, lng, a.premises || []),
    ]);
    const partners = (await core.matchPartners(db, { lat, lng, pincode: a.pincode, area: a.area, floor: 0, has_lift: true })).length;
    const cities = await launchedCities();
    const city = String(a.city || '').trim();
    const sameCity = (x) => x.toLowerCase().replace(/\s+(city|district)$/, '') === city.toLowerCase().replace(/\s+(city|district)$/, '');
    // Unknown city (map had no answer) counts as served: the area and pincode checks still apply.
    const served = partners > 0 || !city || cities.some(sameCity);
    const { premises, ...rest } = a;
    return { ...rest, landmarks: near, buildings: buildings.map(({ name, lat: bl, lng: bg, distanceM }) => ({ name, lat: bl, lng: bg, distanceM })), partners, served, cities };
  });
  async function launchedCities() {
    const s = await S();
    const list = Array.isArray(s.launched_cities) && s.launched_cities.length ? s.launched_cities : [s.city || 'Surat'];
    return list.map((x) => String(x).trim()).filter(Boolean);
  }
  // Areas to choose from for a pin: the map's own answer, what customers nearby chose, the areas the
  // pin is in and the areas partners serve, each with how many partners would deliver there.
  route('GET', '/geo/areas', 'user', async ({ query }) => {
    const lat = Number(query.lat), lng = Number(query.lng);
    if (!(Math.abs(lat) <= 90 && Math.abs(lng) <= 180) || (lat === 0 && lng === 0)) throw bad('pin', 'Bad map position');
    const pincode = /^[1-9]\d{5}$/.test(String(query.pincode || '')) ? String(query.pincode) : '';
    const fromPin = String(query.area || '').trim().slice(0, 60);
    // Google says which areas the pin is in ("Within Pramukh Darshan Society, Dabholi"); the free map's
    // named places within 1.5 km are only a fallback.
    const g = process.env.GOOGLE_MAPS_KEY ? await geo.reverseGeocode(lat, lng).catch(() => null) : null;
    const near = g && g.source === 'google' ? (g.areas || []).map((name) => ({ name, distanceM: null })) : await geo.areasNear(lat, lng);
    const byArea = await db.many(`SELECT DISTINCT a.partner_id, lower(trim(a.area_name)) AS k, trim(a.area_name) AS name FROM areas a JOIN partners p ON p.id = a.partner_id
      WHERE a.active AND p.status = 'approved' AND a.kind = 'area' AND coalesce(trim(a.area_name), '') <> ''`);
    // Areas JalLink customers living within about 2 km chose for themselves (names only, and only
    // where 2 or more agree), most used first.
    const learned = await db.many(`SELECT min(trim(area)) AS name, count(DISTINCT user_id)::int AS n FROM customers
      WHERE lat BETWEEN $1 - 0.02 AND $1 + 0.02 AND lng BETWEEN $2 - 0.02 AND $2 + 0.02 AND coalesce(trim(area), '') <> ''
      GROUP BY lower(trim(area)) HAVING count(DISTINCT user_id) >= 2 ORDER BY count(DISTINCT user_id) DESC LIMIT 8`, [lat, lng]);
    const list = [], seen = new Set();
    const add = (name, source, distanceM = null) => {
      const k = name.toLowerCase();
      if (!name || seen.has(k) || list.length >= 120) return;
      seen.add(k);
      list.push({ name, source, distanceM });
    };
    if (fromPin) add(fromPin, 'pin');
    for (const x of learned) add(x.name, 'learned');
    for (const x of near) add(x.name, 'near', x.distanceM);
    for (const x of byArea) add(x.name, 'served');
    // Partners reaching the pin by map circle or pincode serve every area choice; area partners add to that.
    const base = new Set((await core.matchPartners(db, { lat, lng, pincode, area: null, floor: 0, has_lift: true })).map((m) => m.partnerId));
    for (const x of list) {
      const ids = new Set(base);
      for (const r of byArea) if (r.k === x.name.toLowerCase()) ids.add(r.partner_id);
      x.partners = ids.size;
    }
    return { areas: list };
  });
  route('GET', '/geo/search', 'user', async ({ query }) => geo.search(query));
  route('GET', '/geo/place', 'user', async ({ query }) => {
    const at = await geo.placeLocation(query.id, query.session);
    if (!at) throw bad('place', 'Could not open that place. Move the map to your building instead.');
    return at;
  });

  // ---------------------------------------------------------------- partners
  route('GET', '/partners/near', 'customer', async ({ customer }) => {
    if (customer.lat == null) throw conflict('no_address', 'Set your address first.');
    return { partners: await core.matchPartners(db, customer) };
  });
  // Partners close by who don't deliver here yet (to call and ask).
  route('GET', '/partners/nearby', 'customer', async ({ customer }) => {
    if (customer.lat == null) return { partners: [] };
    const rows = await db.many(`SELECT DISTINCT ON (p.id) p.id, p.business_name AS name, u.name AS owner, u.phone, a.center_lat, a.center_lng
      FROM areas a JOIN partners p ON p.id = a.partner_id JOIN users u ON u.id = p.owner_id WHERE a.active AND p.status = 'approved' AND a.kind = 'circle'`);
    const list = rows.map((r) => ({ id: r.id, name: r.name, owner: r.owner, phone: r.phone, km: Math.round(L.distanceM(r.center_lat, r.center_lng, customer.lat, customer.lng) / 100) / 10 }))
      .filter((r) => r.km <= 10).sort((a, b) => a.km - b.km).slice(0, 5);
    return { partners: list };
  });
  route('GET', '/partners/by-phone', 'customer', async ({ customer, query }) => {
    const phone = L.normPhone(query.phone);
    const p = await db.one(`SELECT p.id FROM partners p JOIN users u ON u.id = p.owner_id WHERE u.phone = $1 AND p.status = 'approved'`, [phone]);
    if (!p) throw notFound('No JalLink partner has this number.');
    const card = await db.one(`SELECT p.id, p.business_name AS name, u.name AS owner, u.phone, p.slots, array_agg(a.name ORDER BY a.created_at) AS areas
      FROM partners p JOIN users u ON u.id = p.owner_id LEFT JOIN areas a ON a.partner_id = p.id AND a.active WHERE p.id = $1 GROUP BY p.id, u.name, u.phone`, [p.id]);
    const match = (await core.matchPartners(db, customer, p.id))[0] || null;
    const s = await S();
    return { partner: { ...card, slots: card.slots.map((c) => ({ code: c, label: core.slotLabel(s, c) })) }, deliversToYou: !!match, offer: match };
  });
  // "Tell me when you deliver here": from the saved address, or (outside the cities JalLink runs in,
  // where no address is saved) from the map pin.
  route('POST', '/waitlist', 'customer', async ({ user, customer, body }) => {
    const text = (v, max) => (v == null ? null : String(v).replace(/\s+/g, ' ').trim().slice(0, max) || null);
    let w;
    if (body && body.lat != null) {
      const lat = Number(body.lat), lng = Number(body.lng);
      if (!(Math.abs(lat) <= 90 && Math.abs(lng) <= 180) || (lat === 0 && lng === 0)) throw bad('pin', 'Bad map position');
      const pin = String(body.pincode || '').replace(/\s/g, '');
      w = { lat, lng, pincode: /^[1-9]\d{5}$/.test(pin) ? pin : null, area: text(body.area, 60), city: text(body.city, 60) };
    } else {
      if (customer.lat == null) throw conflict('no_address', 'Set your address first.');
      w = { lat: customer.lat, lng: customer.lng, pincode: customer.pincode, area: customer.area, city: customer.city };
    }
    await db.query(`INSERT INTO waitlist(user_id, lat, lng, pincode, area, city) VALUES ($1,$2,$3,$4,$5,$6)
      ON CONFLICT (user_id) DO UPDATE SET lat = $2, lng = $3, pincode = $4, area = $5, city = $6, notified_at = NULL, created_at = now()`,
      [user.id, w.lat, w.lng, w.pincode, w.area, w.city]);
    return { ok: true };
  });

  // ---------------------------------------------------------------- plans
  async function planInput(customer, body, partnerIdOverride) {
    const s = await S();
    const bottles = Number(body.bottles);
    if (!s.plan_lengths.includes(bottles)) throw bad('plan', 'Choose one of the plans shown.');
    const schedule = ['daily', 'alternate', 'weekdays'].includes(body.schedule) ? body.schedule : 'daily';
    const weekdays = schedule === 'weekdays' ? [...new Set((body.weekdays || []).map(Number).filter((d) => d >= 1 && d <= 7))].sort() : [];
    if (schedule === 'weekdays' && !weekdays.length) throw bad('weekdays', 'Pick at least one day.');
    const perDelivery = Math.max(1, Math.min(10, Number(body.perDelivery) || 1));
    const partnerId = partnerIdOverride || body.partnerId;
    const match = (await core.matchPartners(db, customer, partnerId))[0];
    if (!match) throw conflict('not_served', 'This partner does not deliver to your address.');
    if (!partnerIdOverride && match.accepting === false) throw conflict('not_accepting', 'This partner is not taking new customers right now.');
    if (!match.slots.some((x) => x.code === body.slot)) throw bad('slot', 'Choose one of the partner’s delivery times.');
    const tomorrow = L.addDays(L.today(), 1);
    const start = body.startDate && body.startDate >= tomorrow ? body.startDate : tomorrow;
    if (L.daysBetween(L.today(), start) > 30) throw bad('start', 'Start within the next 30 days.');
    const validDays = R.validDays(bottles, perDelivery, schedule, weekdays, s.extra_valid_days);
    return { s, bottles, schedule, weekdays, perDelivery, match, start, validDays };
  }
  // One plan for everyone: bottles × partner price, free bottles (₹25 each) if the customer says Yes,
  // and the ₹100 platform fee (GST included).
  async function quote(t, user, customer, body, partnerId) {
    const i = await planInput(customer, body, partnerId);
    const freeAvailable = await core.freeBalance(t, user.id);
    const free = body.useFree ? Math.min(freeAvailable, i.bottles) : 0;
    const b = R.bill({ bottles: i.bottles, price: i.match.price, fee: i.s.plan_fee_paise, free, freeValue: i.s.free_bottle_value_paise });
    const noFree = R.bill({ bottles: i.bottles, price: i.match.price, fee: i.s.plan_fee_paise });
    return { ...i, freeAvailable, bill: b, noFree, bills: { direct: b }, validTill: L.addDays(i.start, i.validDays - 1) };
  }
  route('POST', '/plans/quote', 'customer', async ({ user, customer, body }) => {
    const current = body.renew ? await currentPlan(db, user.id) : null;
    const q = await quote(db, user, customer, body, current ? current.partner_id : null);
    return { partner: { id: q.match.partnerId, name: q.match.name }, price: q.match.price, bottles: q.bottles, start: q.start, validDays: q.validDays, validTill: q.validTill,
      mode: 'direct', modeLocked: true, freeAvailable: q.freeAvailable, freeValue: q.s.free_bottle_value_paise, bill: q.bill, withoutFree: q.noFree, bills: q.bills };
  });

  async function newPayment(t, user, plan, bulk, b) {
    const p = await t.one(`INSERT INTO payments(customer_id, plan_id, bulk_id, base, extra, fee, credit_used, amount, status, free_used) VALUES ($1,$2,$3,$4,$5,$6,$7,$8,'created',$9) RETURNING *`,
      [user.id, plan, bulk, b.base, b.extra || 0, b.fee, b.creditUsed || 0, b.amount, b.free || 0]);
    if (b.creditUsed > 0) await t.query(`INSERT INTO credit_ledger(customer_id, amount, kind, payment_id, note) VALUES ($1,$2,'used',$3,'Used on a plan')`, [user.id, -b.creditUsed, p.id]);
    const o = await pay.createOrder(p.id, p.amount);
    await t.query('UPDATE payments SET gateway = $2, gateway_order = $3 WHERE id = $1', [p.id, o.gateway, o.order]);
    return { id: p.id, amount: p.amount, gateway: o.gateway, order: o.order, keyId: o.keyId || null };
  }

  // Ask a partner for a plan (or renew). Mode is chosen once, at the first plan.
  route('POST', '/plans', 'customer', async ({ user, customer, body }) => {
    if (!user.name) throw bad('name', 'Add your name first.');
    return db.tx(async (t) => {
      const current = await currentPlan(t, user.id);
      if (await pendingRequest(t, user.id)) throw conflict('request_open', 'You already have a request waiting for a partner.');
      const renewal = !!body.renew;
      if (!renewal && current) throw conflict('plan_running', 'You have a plan running. Renew it from My plan.');
      if (renewal && !current) throw conflict('no_plan', 'There is no plan to renew.');
      if (renewal && await queuedPlan(t, user.id)) throw conflict('already_renewed', 'Your next plan is already paid.');
      const mode = 'direct';
      const q = await quote(t, user, customer, body, renewal ? current.partner_id : null);
      const b = q.bill;
      const s = q.s;
      const expires = renewal ? null : R.acceptDeadline(L.clock.now().getTime(), s.accept_window_min, s.accept_hours.from, s.accept_hours.to);
      const plan = await t.one(`INSERT INTO plans(customer_id, partner_id, area_id, member_id, bottles, schedule, weekdays, per_delivery, slot, price, mode, start_date, valid_days, valid_till, status, renewal_of, request_expires_at, free_used)
        VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14,'requested',$15,$16,$17) RETURNING *`,
        [user.id, q.match.partnerId, q.match.areaId, renewal ? current.member_id : null, q.bottles, q.schedule, q.weekdays, q.perDelivery, body.slot, q.match.price, mode,
          q.start, q.validDays, L.addDays(q.start, q.validDays - 1), renewal ? current.id : null, expires, b.free]);
      const payment = await newPayment(t, user, plan.id, null, b);
      return { planId: plan.id, payment, expiresAt: expires, bill: b };
    });
  });

  // Payment done in the app (Razorpay checkout, or the test step). Money is held, not taken.
  route('POST', '/payments/:id/confirm', 'customer', async ({ user, params, body }) => db.tx(async (t) => {
    const p = await t.one('SELECT * FROM payments WHERE id = $1 AND customer_id = $2 FOR UPDATE', [params.id, user.id]);
    if (!p) throw notFound();
    if (p.status !== 'created') return { status: p.status };
    if (p.gateway !== 'test' && !pay.verifySignature(p.gateway_order, body.gatewayPaymentId, body.signature)) throw bad('payment', 'Payment could not be verified.');
    await t.query(`UPDATE payments SET status = 'held', gateway_payment = $2 WHERE id = $1`, [p.id, body.gatewayPaymentId || 'test_' + p.id]);
    if (p.plan_id) {
      const plan = await t.one('SELECT * FROM plans WHERE id = $1', [p.plan_id]);
      if (plan.renewal_of) {
        const r = await core.activatePlan(t, plan, null);
        return { status: 'active', renewal: true, ...r };
      }
      const owner = await t.one('SELECT owner_id FROM partners WHERE id = $1', [plan.partner_id]);
      const c = await t.one('SELECT name FROM users WHERE id = $1', [user.id]);
      await core.notify(t, owner.owner_id, 'new_request', 'New customer request', `${c.name || 'A customer'} wants ${plan.bottles} bottles. Answer by ${L.fmtTime(plan.request_expires_at)}.`, { planId: plan.id });
      return { status: 'waiting', expiresAt: plan.request_expires_at };
    }
    const bulk = await t.one('SELECT * FROM bulk_orders WHERE id = $1', [p.bulk_id]);
    if (bulk.live) { const r = await require('../ops').liveStart(t, bulk); return { status: 'waiting', live: r.stage }; }
    const owner = await t.one('SELECT owner_id FROM partners WHERE id = $1', [bulk.partner_id]);
    await core.notify(t, owner.owner_id, 'bulk_request', 'Bulk order request', `${bulk.bottles} bottles on ${L.fmtDate(L.dstr(bulk.date))}. Answer by ${L.fmtTime(bulk.request_expires_at)}.`, { bulkId: bulk.id });
    return { status: 'waiting' };
  }));

  route('POST', '/plans/:id/cancel-request', 'customer', async ({ user, params }) => db.tx(async (t) => {
    const plan = await t.one(`SELECT * FROM plans WHERE id = $1 AND customer_id = $2 AND status = 'requested' FOR UPDATE`, [params.id, user.id]);
    if (!plan) throw notFound('No open request.');
    await t.query(`UPDATE plans SET status = 'cancelled', ended_at = now(), end_reason = 'customer_cancelled' WHERE id = $1`, [plan.id]);
    const p = await t.one('SELECT * FROM payments WHERE plan_id = $1', [plan.id]);
    if (p) await core.releasePayment(t, p, 'Request cancelled');
    return { ok: true };
  }));

  route('GET', '/plan', 'customer', async ({ user, customer }) => {
    const plan = await currentPlan(db, user.id);
    return { plan: await planDto(db, plan, customer), queued: !!(await queuedPlan(db, user.id)) };
  });

  // Change one day (0 = skip), or make it the usual from now on.
  route('POST', '/plan/day', 'customer', async ({ user, body }) => db.tx(async (t) => {
    const plan = core.pdates(await currentPlan(t, user.id) || {});
    if (!plan.id) throw notFound('No plan running.');
    const date = String(body.date || '');
    const n = Math.max(0, Math.min(10, Number(body.bottles)));
    if (!/^\d{4}-\d{2}-\d{2}$/.test(date) || date <= L.today() || date > plan.valid_till) throw bad('date', 'Choose a day within your plan.');
    if (await core.lockedFor(date)) throw conflict('locked', `Changes for ${L.fmtDate(date)} closed at the cut-off the evening before.`);
    if (body.always && n > 0) {
      await t.query('UPDATE plans SET per_delivery = $2 WHERE id = $1', [plan.id, n]);
      await t.query('DELETE FROM day_changes WHERE plan_id = $1 AND date >= $2', [plan.id, date]);
    } else {
      const usual = R.isScheduleDay(plan, date) ? plan.per_delivery : 0;
      if (n === usual) await t.query('DELETE FROM day_changes WHERE plan_id = $1 AND date = $2', [plan.id, date]);
      else await t.query(`INSERT INTO day_changes(plan_id, date, bottles) VALUES ($1,$2,$3) ON CONFLICT (plan_id, date) DO UPDATE SET bottles = $3, created_at = now()`, [plan.id, date, n]);
    }
    return { ok: true };
  }));

  route('POST', '/plan/pause', 'customer', async ({ user, body }) => db.tx(async (t) => {
    const s = await S();
    const plan = core.pdates(await currentPlan(t, user.id) || {});
    if (!plan.id) throw notFound('No plan running.');
    const from = String(body.from || ''); const days = Number(body.days);
    if (!(days >= 1)) throw bad('days', 'Choose how many days.');
    if (plan.pause_days_used + days > s.pause_days_per_plan) throw conflict('pause_limit', `You can pause ${s.pause_days_per_plan - plan.pause_days_used} more days in this plan.`);
    if (from <= L.today() || await core.lockedFor(from)) throw conflict('locked', 'Choose a start day after the cut-off.');
    await t.query('INSERT INTO pauses(plan_id, from_date, days) VALUES ($1,$2,$3)', [plan.id, from, days]);
    const p = await t.one('UPDATE plans SET pause_days_used = pause_days_used + $2, valid_till = valid_till + $2 WHERE id = $1 RETURNING valid_till', [plan.id, days]);
    return { ok: true, validTill: L.dstr(p.valid_till), back: L.addDays(from, days) };
  }));

  // "Stop after this plan": no refund. Optional end-now: deliveries stop, unused bottles are lost.
  route('POST', '/plan/stop', 'customer', async ({ user, body }) => db.tx(async (t) => {
    const plan = await currentPlan(t, user.id);
    if (!plan) throw notFound('No plan running.');
    if (body.now) {
      if (body.confirm !== 'END') throw bad('confirm', 'Confirm to end the plan now.');
      await core.endPlan(t, plan, 'cancelled');
      return { ok: true, ended: true };
    }
    await t.query('UPDATE plans SET renews = false WHERE id = $1', [plan.id]);
    return { ok: true, ended: false };
  }));

  // ---------------------------------------------------------------- history
  route('GET', '/deliveries', 'customer', async ({ user }) => {
    const rows = await db.many(`SELECT d.id, d.date::text, d.bottles, d.status, d.delivered_at, d.report_until, d.bulk_id IS NOT NULL AS bulk, p.business_name AS partner,
      (SELECT status FROM disputes WHERE delivery_id = d.id) AS dispute
      FROM deliveries d JOIN partners p ON p.id = d.partner_id WHERE d.customer_id = $1 AND d.date <= $2 ORDER BY d.date DESC, d.created_at DESC LIMIT 60`, [user.id, L.today()]);
    const skipped = await db.many(`SELECT c.date::text FROM day_changes c JOIN plans p ON p.id = c.plan_id WHERE p.customer_id = $1 AND c.bottles = 0 AND c.date <= $2 ORDER BY c.date DESC LIMIT 30`, [user.id, L.today()]);
    return { deliveries: rows, skipped: skipped.map((x) => x.date) };
  });
  route('GET', '/payments', 'customer', async ({ user }) => ({
    payments: await db.many(`SELECT pay.id, pay.amount, pay.base, pay.extra, pay.fee, pay.credit_used, pay.free_used, pay.status, pay.created_at, pl.bottles AS plan_bottles, pl.mode, b.bottles AS bulk_bottles
      FROM payments pay LEFT JOIN plans pl ON pl.id = pay.plan_id LEFT JOIN bulk_orders b ON b.id = pay.bulk_id
      WHERE pay.customer_id = $1 AND pay.status <> 'created' ORDER BY pay.created_at DESC LIMIT 60`, [user.id]),
  }));

  // ---------------------------------------------------------------- problem with a delivery
  route('POST', '/deliveries/:id/report', 'customer', async ({ user, params, body }) => db.tx(async (t) => {
    const d = await t.one('SELECT * FROM deliveries WHERE id = $1 AND customer_id = $2 FOR UPDATE', [params.id, user.id]);
    if (!d) throw notFound();
    if (d.status !== 'delivered') throw conflict('not_open', 'This delivery can’t be reported.');
    if (new Date(d.report_until) < L.clock.now()) throw conflict('too_late', 'The time to report this delivery has passed. Contact JalLink support.');
    const reasons = ['not_received', 'damaged', 'quality', 'wrong_count', 'other'];
    const reason = reasons.includes(body.reason) ? body.reason : 'other';
    await t.query(`INSERT INTO disputes(delivery_id, customer_id, partner_id, reason, details) VALUES ($1,$2,$3,$4,$5)`, [d.id, user.id, d.partner_id, reason, String(body.details || '').slice(0, 500) || null]);
    await t.query(`UPDATE deliveries SET status = 'disputed' WHERE id = $1`, [d.id]);
    await t.query(`UPDATE wallet_ledger SET available_at = NULL WHERE delivery_id = $1`, [d.id]);
    const owner = await t.one('SELECT owner_id FROM partners WHERE id = $1', [d.partner_id]);
    const c = await t.one('SELECT name FROM users WHERE id = $1', [user.id]);
    await core.notify(t, owner.owner_id, 'dispute', `${c.name || 'A customer'} reported a problem`, reason === 'not_received' ? 'They say the bottle did not come. Deliver it today or reply.' : 'Open the app to see and reply.', { deliveryId: d.id });
    return { ok: true };
  }));

  // ---------------------------------------------------------------- bulk orders (no plan bottles used)
  route('POST', '/bulk', 'customer', async ({ user, customer, body }) => db.tx(async (t) => {
    const s = await S();
    const bottles = Number(body.bottles);
    if (!(bottles >= s.bulk_min_bottles)) throw bad('bottles', `At least ${s.bulk_min_bottles} bottles.`);
    const date = String(body.date || '');
    if (date <= L.today() || L.daysBetween(L.today(), date) > 30) throw bad('date', 'Choose a day from tomorrow, within 30 days.');
    const plan = await currentPlan(t, user.id);
    const partnerId = body.partnerId || (plan && plan.partner_id);
    const match = partnerId ? (await core.matchPartners(t, customer, partnerId))[0] : null;
    if (!match) throw conflict('not_served', 'Choose a partner who delivers to you.');
    if (!match.slots.some((x) => x.code === body.slot)) throw bad('slot', 'Choose one of the partner’s delivery times.');
    const b = { base: bottles * match.price, extra: 0, fee: s.bulk_fee_paise, creditUsed: 0 }; b.amount = b.base + b.fee;
    if (body.quote) return { bill: b, price: match.price };
    const expires = R.acceptDeadline(L.clock.now().getTime(), s.accept_window_min, s.accept_hours.from, s.accept_hours.to);
    const bulk = await t.one(`INSERT INTO bulk_orders(customer_id, partner_id, area_id, bottles, date, slot, price, status, request_expires_at) VALUES ($1,$2,$3,$4,$5,$6,$7,'requested',$8) RETURNING id`,
      [user.id, match.partnerId, match.areaId, bottles, date, body.slot, match.price, expires]);
    return { bulkId: bulk.id, payment: await newPayment(t, user, null, bulk.id, b), bill: b };
  }));
  route('GET', '/bulk', 'customer', async ({ user }) => ({
    orders: await db.many(`SELECT b.id, b.bottles, b.date::text, b.slot, b.status, b.price, p.business_name AS partner FROM bulk_orders b JOIN partners p ON p.id = b.partner_id
      WHERE b.customer_id = $1 AND b.status IN ('requested','accepted') ORDER BY b.date`, [user.id]),
  }));

  // ---------------------------------------------------------------- levels
  // The 15% / 10-level scheme is switched off (31 Dec 2026). Invite codes replace it (routes/v4.js).
  route('GET', '/levels', 'customer', async () => ({ mode: 'direct', credit: 0, earned: 0, used: 0, given: 0, received: 0, giveMax: 0, receiveMax: 0, levels: [], off: true }));

  // ---------------------------------------------------------------- notifications, devices, support, delete
  route('GET', '/notifications', 'user', async ({ user }) => ({ items: await db.many('SELECT id, kind, title, body, data, read_at, created_at FROM notifications WHERE user_id = $1 ORDER BY created_at DESC LIMIT 80', [user.id]) }));
  route('POST', '/notifications/read', 'user', async ({ user }) => { await db.query('UPDATE notifications SET read_at = now() WHERE user_id = $1 AND read_at IS NULL', [user.id]); return { ok: true }; });
  route('PUT', '/me/notify', 'customer', async ({ user, customer, body }) => {
    const n = { ...customer.notify };
    for (const k of ['reminder', 'plan', 'delivery', 'levels', 'news']) if (k in body) n[k] = !!body[k];
    await db.query('UPDATE customers SET notify = $2 WHERE user_id = $1', [user.id, JSON.stringify(n)]);
    return { notify: n };
  });
  route('POST', '/devices', 'user', async ({ user, body }) => {
    const token = String(body.token || '').slice(0, 400);
    if (!token) throw bad('token');
    await db.query(`INSERT INTO devices(user_id, token, platform) VALUES ($1,$2,$3) ON CONFLICT (user_id, token) DO UPDATE SET updated_at = now()`, [user.id, token, body.platform || 'android']);
    return { ok: true };
  });
  route('POST', '/support', 'user', async ({ user, body }) => {
    const kinds = ['report_partner', 'move_address', 'change_mode', 'other'];
    await db.query('INSERT INTO support_requests(user_id, kind, message) VALUES ($1,$2,$3)', [user.id, kinds.includes(body.kind) ? body.kind : 'other', String(body.message || '').slice(0, 1000)]);
    return { ok: true };
  });
  route('POST', '/me/delete/otp', 'user', async ({ user }) => require('../services/otp')(db).issue(user.phone, 'delete'));
  route('POST', '/me/delete', 'user', async ({ user, body }) => {
    if (body.code != null) await require('../services/otp')(db).check(user.phone, body.code, 'delete');
    else if (String(body.confirm || '').trim().toUpperCase() !== 'DELETE') throw bad('confirm', 'Enter the code we sent by SMS.');
    const owner = await db.one(`SELECT id FROM partners WHERE owner_id = $1 AND status IN ('pending','approved')`, [user.id]);
    if (owner) throw conflict('owner', 'You own a water business on JalLink. Write to JalLink from Help to close it; we then delete your account.');
    await db.tx((t) => core.deleteAccount(t, user.id));
    return { ok: true };
  });
};
