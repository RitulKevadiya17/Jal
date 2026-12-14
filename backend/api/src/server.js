'use strict';
// JalLink demo API — Node 20+ built-ins only (no npm install needed).
// Env: DATABASE_URL (required), JWT_SECRET (required), DEMO_OTP (default 1234), PORT (default 8080)

const http = require('http');
const crypto = require('crypto');
const { Pool } = require('./pg');

const DB_URL = process.env.DATABASE_URL;
const SECRET = process.env.JWT_SECRET || 'dev-secret-change-me';
const DEMO_OTP = process.env.DEMO_OTP || '1234';
const PORT = Number(process.env.PORT || 8080);
if (!DB_URL) { console.error('DATABASE_URL is not set'); process.exit(1); }
const db = new Pool(DB_URL, Number(process.env.PG_POOL || 5));

// ---------------------------------------------------------------- helpers
class HttpError extends Error { constructor(status, code, message) { super(message || code); this.status = status; this.code = code; } }
const bad = (code, msg) => new HttpError(400, code, msg);
const notFound = (msg) => new HttpError(404, 'not_found', msg || 'Not found');

function sign(payload) {
  const body = Buffer.from(JSON.stringify({ ...payload, exp: Date.now() + 30 * 864e5 })).toString('base64url');
  const sig = crypto.createHmac('sha256', SECRET).update(body).digest('base64url');
  return `${body}.${sig}`;
}
function verify(token) {
  if (!token) return null;
  const [body, sig] = token.split('.');
  if (!body || !sig) return null;
  const expect = crypto.createHmac('sha256', SECRET).update(body).digest('base64url');
  if (sig.length !== expect.length || !crypto.timingSafeEqual(Buffer.from(sig), Buffer.from(expect))) return null;
  const p = JSON.parse(Buffer.from(body, 'base64url').toString());
  return p.exp > Date.now() ? p : null;
}
const normPhone = (p) => {
  const d = String(p || '').replace(/\D/g, '').slice(-10);
  if (!/^[6-9]\d{9}$/.test(d)) throw bad('invalid_phone', 'Enter a valid 10-digit mobile number');
  return '+91' + d;
};
const initials = (n) => (n || '?').trim().split(/\s+/).map((x) => x[0]).slice(0, 2).join('').toUpperCase();
const istToday = () => new Date(Date.now() + 5.5 * 3600e3).toISOString().slice(0, 10);
const addDays = (d, n) => { const x = new Date(d + 'T00:00:00Z'); x.setUTCDate(x.getUTCDate() + n); return x.toISOString().slice(0, 10); };
const hhmm = (iso) => { const d = new Date(new Date(iso).getTime() + 5.5 * 3600e3); return d.toISOString().slice(11, 16); };
const slotLabel = (s, e) => {
  const f = (t) => { let [h] = t.split(':').map(Number); const ap = h >= 12 ? 'PM' : 'AM'; h = h % 12 || 12; return [h, ap]; };
  const [a, ap1] = f(s); const [b, ap2] = f(e);
  return ap1 === ap2 ? `${a}–${b} ${ap2}` : `${a} ${ap1}–${b} ${ap2}`;
};
async function setting(key, fallback) {
  const r = await db.one('SELECT value FROM settings WHERE key = $1', [key]);
  return r ? r.value : fallback;
}
function distanceKm(lat1, lng1, lat2, lng2) {
  const R = 6371, dLat = (lat2 - lat1) * Math.PI / 180, dLng = (lng2 - lng1) * Math.PI / 180;
  const a = Math.sin(dLat / 2) ** 2 + Math.cos(lat1 * Math.PI / 180) * Math.cos(lat2 * Math.PI / 180) * Math.sin(dLng / 2) ** 2;
  return Math.round(2 * R * Math.asin(Math.sqrt(a)) * 10) / 10;
}
// Handover code the customer shows; the server stores only its hash.
const handoverCode = (nonce) => String(parseInt(crypto.createHmac('sha256', SECRET).update(nonce).digest('hex').slice(0, 8), 16) % 10000).padStart(4, '0');

// ---------------------------------------------------------------- router
const routes = [];
const route = (method, path, auth, fn) => {
  const keys = [];
  const re = new RegExp('^' + path.replace(/:(\w+)/g, (_, k) => { keys.push(k); return '([^/]+)'; }) + '$');
  routes.push({ method, re, keys, auth, fn });
};

async function readJson(req) {
  const chunks = []; let size = 0;
  for await (const c of req) { size += c.length; if (size > 1e6) throw bad('too_large'); chunks.push(c); }
  if (!chunks.length) return {};
  try { return JSON.parse(Buffer.concat(chunks).toString()); } catch { throw bad('invalid_json'); }
}

const server = http.createServer(async (req, res) => {
  res.setHeader('Access-Control-Allow-Origin', '*');
  res.setHeader('Access-Control-Allow-Headers', 'authorization, content-type');
  res.setHeader('Access-Control-Allow-Methods', 'GET, POST, PUT, DELETE, OPTIONS');
  if (req.method === 'OPTIONS') { res.writeHead(204); return res.end(); }
  const url = new URL(req.url, 'http://x');
  const started = Date.now();
  let status = 200, out;
  try {
    const r = routes.find((x) => x.method === req.method && x.re.test(url.pathname));
    if (!r) throw notFound('No such endpoint');
    const m = url.pathname.match(r.re);
    const params = Object.fromEntries(r.keys.map((k, i) => [k, decodeURIComponent(m[i + 1])]));
    const token = (req.headers.authorization || '').replace(/^Bearer /, '');
    const who = verify(token);
    if (r.auth && !who) throw new HttpError(401, 'unauthorized', 'Please log in again');
    if (r.auth === 'customer' && who.role !== 'customer') throw new HttpError(403, 'forbidden');
    if ((r.auth === 'partner' || r.auth === 'partner-setup') && who.role !== 'partner') throw new HttpError(403, 'forbidden');
    if (r.auth === 'partner' && !who.pid) throw new HttpError(409, 'setup_required', 'Finish setting up your delivery business first.');
    const body = req.method === 'GET' ? {} : await readJson(req);
    out = await r.fn({ params, query: Object.fromEntries(url.searchParams), body, who });
  } catch (e) {
    status = e.status || (e.code === '23505' ? 409 : e.code && /^2/.test(e.code) ? 400 : 500);
    out = { error: e instanceof HttpError ? e.code : (status === 500 ? 'server_error' : 'invalid'), message: status === 500 ? 'Something went wrong. Please try again.' : e.message };
    if (status === 500) console.error(e);
  }
  const json = JSON.stringify(out ?? {});
  res.writeHead(status, { 'Content-Type': 'application/json; charset=utf-8' });
  res.end(json);
  console.log(`${req.method} ${url.pathname} ${status} ${Date.now() - started}ms`);
});

// ================================================================= AUTH
route('GET', '/', null, async () => ({ name: 'JalLink API', ok: true }));
route('GET', '/health', null, async () => { await db.one('SELECT 1'); return { ok: true, time: new Date().toISOString() }; });

route('POST', '/auth/otp', null, async ({ body }) => {
  const phone = normPhone(body.phone);
  await db.query(`INSERT INTO otp_requests(phone, code_hash, role, expires_at) VALUES ($1, $2, $3, now() + interval '5 minutes')`,
    [phone, crypto.createHash('sha256').update(DEMO_OTP).digest('hex'), body.role === 'partner' ? 'partner_owner' : 'customer']).catch((e) => console.error('otp log', e.message));
  return { sent: true, demo: true, length: DEMO_OTP.length };
});

route('POST', '/auth/verify', null, async ({ body }) => {
  const phone = normPhone(body.phone);
  if (String(body.code) !== DEMO_OTP) throw bad('wrong_code', 'That code is not right. Check and try again.');
  const role = body.role === 'partner' ? 'partner' : 'customer';
  return db.tx(async (t) => {
    let u = await t.one('SELECT id, full_name FROM users WHERE phone = $1', [phone]);
    const isNew = !u;
    if (!u) u = await t.one('INSERT INTO users(phone) VALUES ($1) RETURNING id, full_name', [phone]);
    if (role === 'customer') {
      await t.query(`INSERT INTO user_roles(user_id, role) VALUES ($1, 'customer') ON CONFLICT DO NOTHING`, [u.id]);
      await t.query(`INSERT INTO referral_accounts(user_id, code, give_limit, take_limit)
                     VALUES ($1, $2, 3, 10) ON CONFLICT DO NOTHING`, [u.id, 'JAL-' + crypto.createHash('md5').update(u.id).digest('hex').slice(0, 6).toUpperCase()]);
      const addr = await t.one('SELECT 1 FROM addresses WHERE user_id = $1 AND is_default AND deleted_at IS NULL', [u.id]);
      return { token: sign({ uid: u.id, role }), role, isNew: isNew || !addr, name: u.full_name };
    }
    let m = await t.one('SELECT id, partner_id, role FROM partner_members WHERE user_id = $1 AND is_active', [u.id]);
    if (!m) {
      // A fleet owner added this number as a rider: join that team now.
      const inv = await t.one(`SELECT * FROM partner_invites WHERE phone = $1 AND accepted_at IS NULL AND cancelled_at IS NULL
                               ORDER BY created_at DESC LIMIT 1 FOR UPDATE`, [phone]);
      if (inv) m = await joinAsRider(t, inv, u);
    }
    if (!m) {
      // New delivery partner: they set up their business next (POST /partner/register).
      return { token: sign({ uid: u.id, role }), role, isNew: true, needsSetup: true, name: u.full_name };
    }
    return { token: sign({ uid: u.id, role, pid: m.partner_id, mid: m.id }), role, isNew: false, memberRole: m.role };
  });
});

// ================================================================= CUSTOMER
async function partnerDto(p, lat, lng) {
  const slots = await db.many('SELECT starts::text, ends::text FROM delivery_slots WHERE partner_id = $1 AND is_active ORDER BY starts', [p.id]);
  const areas = await db.many(`SELECT name, city, center_lat, center_lng FROM partner_service_areas WHERE partner_id = $1 AND status = 'approved' ORDER BY created_at`, [p.id]);
  const dist = (x) => (lat != null ? distanceKm(lat, lng, x.center_lat, x.center_lng) : 0);
  const near = areas.slice().sort((x, y) => dist(x) - dist(y));
  const area = near[0] && { name: near.map((x) => x.name).join(', '), center_lat: near[0].center_lat, center_lng: near[0].center_lng };
  const owner = await db.one('SELECT phone FROM users WHERE id = $1', [p.owner_user_id]);
  const since = new Date(p.created_at).getUTCFullYear();
  return {
    id: p.id, name: p.business_name, initials: initials(p.business_name), rating: Number(p.rating_avg), ratingCount: p.rating_count,
    km: area && lat != null ? distanceKm(lat, lng, area.center_lat, area.center_lng) : 0, area: area ? area.name : '',
    slots: slots.map((s) => slotLabel(s.starts, s.ends)).join(', '), since: String(since),
    tag: Date.now() - new Date(p.created_at).getTime() < 90 * 864e5 ? 'New on JalLink' : (p.rating_count > 300 ? 'Most chosen nearby' : null),
    phone: owner ? owner.phone.replace('+91', '').replace(/(\d{5})(\d{5})/, '$1 $2') : '',
    acceptingNew: p.accepting_new && p.has_capacity !== false, waterSource: p.water_source, bisLicence: p.bis_licence_no,
    labTest: p.last_lab_test,
  };
}

async function plansFor(partnerId) {
  const rows = await db.many(`SELECT pl.id, pl.jar_count AS jars, pl.validity_days, r.tier, r.price
    FROM partner_rates r JOIN plan_catalog pl ON pl.id = r.plan_id
    WHERE r.partner_id = $1 AND pl.is_active AND (r.effective_to IS NULL OR r.effective_to >= current_date)
    ORDER BY r.tier, pl.sort_order`, [partnerId]);
  const map = { standard: [], premium: [] };
  rows.forEach((r) => map[r.tier].push({ id: r.id, jars: r.jars, validityDays: r.validity_days, price: Number(r.price) }));
  return map;
}

async function customerState(uid) {
  const user = await db.one('SELECT id, phone, full_name, email FROM users WHERE id = $1', [uid]);
  const a = await db.one('SELECT * FROM addresses WHERE user_id = $1 AND is_default AND deleted_at IS NULL ORDER BY created_at DESC LIMIT 1', [uid]);
  const premiumFrom = Number(await setting('premium_from_floor', 2));
  const address = a && { id: a.id, label: a.label, line1: a.line1, area: [a.line2, [a.city, a.pincode].filter(Boolean).join(' ')].filter(Boolean).join(', '), landmark: a.landmark, floor: a.floor, lat: a.lat, lng: a.lng, pincode: a.pincode };
  const tier = a && a.floor >= premiumFrom ? 'premium' : 'standard';

  // live (active/paused/pending) subscription first, else none
  const s = await db.one(`SELECT s.*, pl.validity_days FROM subscriptions s JOIN plan_catalog pl ON pl.id = s.plan_id
    WHERE s.user_id = $1 AND s.status IN ('active','paused','pending_payment') ORDER BY s.created_at DESC LIMIT 1`, [uid]);
  const conn = await db.one(`SELECT c.*, o.total, u.full_name AS rider_name FROM partner_connections c
    LEFT JOIN orders o ON o.id = c.order_id LEFT JOIN partner_members m ON m.id = c.rider_member_id LEFT JOIN users u ON u.id = m.user_id
    WHERE c.user_id = $1 ORDER BY c.requested_at DESC LIMIT 1`, [uid]);
  const partnerId = (s && s.partner_id) || (conn && ['requested', 'accepted'].includes(conn.status) && conn.partner_id) || null;
  const p = partnerId ? await db.one('SELECT * FROM partners WHERE id = $1', [partnerId]) : null;

  let schedule = null, skipped = [], upcoming = [], next = null;
  if (s) {
    const sc = await db.one(`SELECT sc.*, ds.starts::text, ds.ends::text FROM schedules sc JOIN delivery_slots ds ON ds.id = sc.slot_id
      WHERE sc.subscription_id = $1 ORDER BY sc.effective_from DESC, sc.created_at DESC LIMIT 1`, [s.id]);
    if (sc) {
      schedule = { frequency: sc.frequency, weekdays: sc.weekdays || [], jarsPerDelivery: sc.jars_per_delivery, slot: slotLabel(sc.starts, sc.ends), slotId: sc.slot_id };
      const today = istToday();
      const days = await db.many(`SELECT d::date::text AS day FROM generate_series($2::date, $2::date + 20, '1 day') d,
          LATERAL (SELECT * FROM schedules x WHERE x.id = $1) x WHERE schedule_due(x, d::date) AND d::date BETWEEN $3::date AND $4::date`,
      [sc.id, today, s.starts_on, s.ends_on]);
      skipped = (await db.many(`SELECT delivery_date::text AS d FROM deliveries WHERE subscription_id = $1 AND status = 'skipped' AND delivery_date >= $2`, [s.id, today])).map((x) => x.d);
      upcoming = days.map((x) => x.day);
      next = upcoming.find((d) => !skipped.includes(d) && (d > today || new Date().getUTCHours() + 5.5 < 11)) || null;
    }
  }
  const pauses = s ? await db.many(`SELECT from_date::text, to_date::text FROM subscription_pauses WHERE subscription_id = $1 AND cancelled_at IS NULL AND to_date >= current_date`, [s.id]) : [];

  // credit + referral
  const bal = await db.one('SELECT * FROM v_credit_balance WHERE user_id = $1', [uid]);
  const entries = await db.many(`SELECT note, entry_type, amount, created_at FROM credit_ledger WHERE user_id = $1 AND state <> 'void' ORDER BY created_at DESC LIMIT 30`, [uid]);
  const given = await db.many(`SELECT i.id, i.slot_no, i.status, i.to_phone, COALESCE(u.full_name, i.to_phone) AS name, i.created_at, i.responded_at
    FROM referral_invites i LEFT JOIN users u ON u.id = i.to_user_id WHERE i.from_user_id = $1 AND i.status IN ('pending','accepted') ORDER BY i.slot_no`, [uid]);
  const received = await db.many(`SELECT i.id, i.slot_no, u.full_name AS name, i.responded_at FROM referral_invites i JOIN users u ON u.id = i.from_user_id
    WHERE (i.to_user_id = $1) AND i.status = 'accepted' ORDER BY i.responded_at`, [uid]);
  const pendingIn = await db.many(`SELECT i.id, i.slot_no, u.full_name AS name FROM referral_invites i JOIN users u ON u.id = i.from_user_id
    WHERE i.to_phone = $1 AND i.status = 'pending' AND i.expires_at > now() ORDER BY i.created_at DESC`, [user.phone]);
  const inviter = received[0] || null;
  const biz = await db.one(`SELECT b.*, c.name AS category FROM business_profiles b JOIN business_categories c ON c.id = b.category_id WHERE b.user_id = $1 LIMIT 1`, [uid]);
  const unread = await db.one('SELECT count(*)::int AS n FROM notifications WHERE user_id = $1 AND read_at IS NULL', [uid]);
  const fmt = (d) => new Date(d).toLocaleDateString('en-GB', { day: '2-digit', month: 'short', year: 'numeric', timeZone: 'Asia/Kolkata' });

  return {
    user: { id: user.id, name: user.full_name || '', phone: user.phone, email: user.email },
    address, tier,
    partner: p ? await partnerDto(p, a && a.lat, a && a.lng) : null,
    subscription: s && {
      id: s.id, partnerId: s.partner_id, tier: s.tier, status: s.status, paused: s.status === 'paused' || pauses.length > 0,
      plan: { id: s.plan_id, jars: s.jars_total, validityDays: s.validity_days, price: Number(s.price_paid) },
      jarsUsed: s.jars_used, startsOn: s.starts_on, endsOn: s.ends_on, pricePaid: Number(s.price_paid), pausedDaysUsed: s.paused_days_used,
    },
    schedule, skipped, upcoming, nextDelivery: next, pauses,
    connection: conn && {
      id: conn.id, status: conn.status, partnerId: conn.partner_id, amountHeld: Number(conn.total || 0),
      requestedAt: conn.requested_at, respondBy: conn.respond_by, rider: conn.rider_name, firstDelivery: conn.first_delivery_on, declineReason: conn.decline_reason,
    },
    credit: {
      available: Number(bal ? bal.available : 0), received: Number(bal ? bal.earned_total : 0), used: Number(bal ? bal.used_total : 0),
      entries: entries.map((e) => ({ title: e.note || (e.entry_type === 'used' ? 'Used on plan' : 'Referral credit'), detail: fmt(e.created_at), amount: Number(e.amount) })),
    },
    referral: {
      given: given.map((g) => ({ id: g.id, slot: g.slot_no, name: g.name, phone: g.to_phone, status: g.status === 'accepted' ? 'used' : 'waiting', date: fmt(g.responded_at || g.created_at) })),
      received: received.map((r) => ({ name: r.name, level: `Level ${r.slot_no}`, date: fmt(r.responded_at), monthly: 2500 + ((r.name.length * 500) % 1500) })),
      takeUsed: received.length, takeLimit: 10, giveLimit: 3,
      pending: pendingIn.map((x) => ({ id: x.id, name: x.name, level: x.slot_no })),
      inviter: inviter && { name: inviter.name },
    },
    business: biz && { id: biz.id, name: biz.name, category: biz.category, listed: biz.is_listed, description: biz.description, phone: biz.contact_phone },
    unread: unread.n,
  };
}

route('GET', '/me', 'customer', async ({ who }) => customerState(who.uid));

route('PUT', '/me/profile', 'customer', async ({ who, body }) => {
  await db.query('UPDATE users SET full_name = COALESCE($2, full_name), email = COALESCE($3, email) WHERE id = $1', [who.uid, body.name || null, body.email || null]);
  return customerState(who.uid);
});

route('POST', '/me/address', 'customer', async ({ who, body }) => {
  if (!body.line1) throw bad('line1_required', 'Enter house / flat / building');
  const lat = Number(body.lat), lng = Number(body.lng);
  if (!isFinite(lat) || !isFinite(lng)) throw bad('location_required', 'Place the pin on your building');
  const pin = /\b([1-9]\d{5})\b/.exec(body.pincode || body.area || '');
  const area = String(body.line2 || (body.area || '').split(',')[0] || '').trim() || null;
  const city = String(body.city || (body.area || '').split(',')[1] || area || '').replace(/\b\d{6}\b/, '').trim() || 'Unknown';
  await db.tx(async (t) => {
    if (body.name) await t.query('UPDATE users SET full_name = $2 WHERE id = $1', [who.uid, body.name]);
    await t.query(`UPDATE addresses SET is_default = false WHERE user_id = $1 AND is_default AND label <> 'Business'`, [who.uid]);
    await t.query(`INSERT INTO addresses(user_id, label, line1, line2, landmark, city, pincode, lat, lng, floor, is_default)
                   VALUES ($1, 'Home', $2, $3, $4, $5, $6, $7, $8, $9, true)`,
    [who.uid, body.line1, area, body.landmark || null, city, pin ? pin[1] : null, lat, lng, Number(body.floor) || 0]);
  });
  return customerState(who.uid);
});

route('GET', '/partners', 'customer', async ({ query, who }) => {
  let lat = query.lat ? Number(query.lat) : NaN, lng = query.lng ? Number(query.lng) : NaN;
  if (!isFinite(lat) || !isFinite(lng)) {
    const a = await db.one('SELECT lat, lng FROM addresses WHERE user_id = $1 AND is_default AND deleted_at IS NULL', [who.uid]);
    if (!a) throw bad('address_required', 'Set your address first');
    lat = a.lat; lng = a.lng;
  }
  const rows = await db.many(`SELECT p.*, f.has_capacity FROM partners_for_point($1, $2) f JOIN partners p ON p.id = f.partner_id`, [lat, lng]);
  const list = await Promise.all(rows.map((p) => partnerDto(p, lat, lng)));
  list.sort((a, b) => (a.acceptingNew === b.acceptingNew ? a.km - b.km : a.acceptingNew ? -1 : 1));
  return { served: list.length > 0, partners: list };
});

route('GET', '/partners/:id', 'customer', async ({ params, who }) => {
  const p = await db.one('SELECT * FROM partners WHERE id = $1', [params.id]);
  if (!p) throw notFound('Partner not found');
  const a = await db.one('SELECT lat, lng FROM addresses WHERE user_id = $1 AND is_default AND deleted_at IS NULL', [who.uid]);
  return { partner: await partnerDto(p, a && a.lat, a && a.lng), plans: await plansFor(p.id) };
});

route('POST', '/waitlist', 'customer', async ({ who }) => {
  const a = await db.one('SELECT id, lat, lng, pincode FROM addresses WHERE user_id = $1 AND is_default AND deleted_at IS NULL', [who.uid]);
  if (!a) throw bad('address_required');
  await db.query(`INSERT INTO area_waitlist(user_id, address_id, lat, lng, pincode) VALUES ($1,$2,$3,$4,$5) ON CONFLICT DO NOTHING`, [who.uid, a.id, a.lat, a.lng, a.pincode]);
  return { ok: true };
});

async function quote(t, uid, { partnerId, planId, tier, mode, useCredit }) {
  const rate = await t.one(`SELECT r.price, pl.jar_count, pl.validity_days FROM partner_rates r JOIN plan_catalog pl ON pl.id = r.plan_id
    WHERE r.partner_id = $1 AND r.plan_id = $2 AND r.tier = $3 AND (r.effective_to IS NULL OR r.effective_to >= current_date)
    ORDER BY r.effective_from DESC LIMIT 1`, [partnerId, planId, tier]);
  if (!rate) throw bad('plan_not_available', 'This plan is not available from this partner');
  const subtotal = Number(rate.price);
  const pct = Number(await setting('instant_discount_pct', 5));
  let saveMode = mode === 'referral' ? 'referral' : mode === 'none' ? 'none' : 'instant';
  let referrer = null;
  if (saveMode === 'referral') {
    referrer = await t.one(`SELECT from_user_id AS id FROM referral_invites WHERE to_user_id = $1 AND status = 'accepted' ORDER BY responded_at LIMIT 1`, [uid]);
    if (!referrer) saveMode = 'none';
  }
  const instant = saveMode === 'instant' ? Math.floor((subtotal * pct) / 100 / 100) * 100 : 0; // whole rupees, as shown in the app
  const bal = await t.one('SELECT available FROM v_credit_balance WHERE user_id = $1', [uid]);
  const credit = useCredit ? Math.min(Number(bal ? bal.available : 0), subtotal - instant) : 0;
  return { subtotal, instantDiscount: instant, instantPct: pct, creditUsed: credit, total: subtotal - instant - credit, saveMode, referrer: referrer && referrer.id, jars: rate.jar_count, validityDays: rate.validity_days };
}

route('POST', '/checkout/quote', 'customer', async ({ who, body }) => db.tx((t) => quote(t, who.uid, body)));

// Pay for a plan. Demo: payment is treated as AUTHORIZED instantly (Razorpay test mode later).
route('POST', '/orders', 'customer', async ({ who, body }) => {
  await db.tx(async (t) => {
    const a = await t.one('SELECT * FROM addresses WHERE user_id = $1 AND is_default AND deleted_at IS NULL', [who.uid]);
    if (!a) throw bad('address_required', 'Set your address first');
    const premiumFrom = Number(await setting('premium_from_floor', 2));
    const tier = body.tier || (a.floor >= premiumFrom ? 'premium' : 'standard');
    const q = await quote(t, who.uid, { ...body, tier });
    const live = await t.one(`SELECT * FROM subscriptions WHERE user_id = $1 AND status IN ('active','paused') ORDER BY created_at DESC LIMIT 1`, [who.uid]);
    const open = await t.one(`SELECT id FROM partner_connections WHERE user_id = $1 AND address_id = $2 AND status = 'requested'`, [who.uid, a.id]);
    if (open) throw bad('request_open', 'You already have a request waiting for a partner');
    const sameAccepted = live && live.partner_id === body.partnerId;
    const p = await t.one('SELECT * FROM partners WHERE id = $1', [body.partnerId]);
    if (!p || p.status !== 'active') throw bad('partner_unavailable');
    if (!sameAccepted && !p.accepting_new) throw bad('partner_full', 'This partner is not taking new customers right now');

    const orderNo = 'JL-' + (30000 + Math.floor(Math.random() * 900000));
    const order = await t.one(`INSERT INTO orders(order_no, user_id, partner_id, address_id, type, plan_id, tier, jar_count, subtotal, save_mode,
        instant_discount_pct, instant_discount, referrer_user_id, credit_used, total, status, idempotency_key, paid_at)
      VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14,$15,$16,$17,$18) RETURNING id`,
    [orderNo, who.uid, body.partnerId, a.id, live ? 'recharge' : 'plan', body.planId, tier, q.jars, q.subtotal, q.saveMode,
      q.saveMode === 'instant' ? q.instantPct : 0, q.instantDiscount, q.referrer, q.creditUsed, q.total,
      sameAccepted ? 'paid' : 'created', body.idempotencyKey || crypto.randomUUID(), sameAccepted ? new Date() : null]);
    await t.query(`INSERT INTO payments(order_id, provider_order_id, provider_payment_id, method, amount, status, signature_verified)
                   VALUES ($1, $2, $3, $4, $5, $6, true)`,
    [order.id, 'order_demo_' + order.id.slice(0, 8), 'pay_demo_' + order.id.slice(0, 8), body.method || 'upi', q.total, sameAccepted ? 'captured' : 'authorized']);
    if (q.creditUsed > 0) {
      await t.query(`INSERT INTO credit_ledger(user_id, entry_type, state, amount, order_id, note) VALUES ($1, 'used', 'available', $2, $3, $4)`,
        [who.uid, -q.creditUsed, order.id, `Used on ${q.jars}-bottle plan`]);
    }
    const startsOn = sameAccepted ? live.ends_on : istToday();
    const sub = await t.one(`INSERT INTO subscriptions(user_id, partner_id, address_id, order_id, plan_id, tier, jars_total, price_paid, starts_on, ends_on, status)
      VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9::date,$9::date + $10::int,$11) RETURNING id`,
    [who.uid, body.partnerId, a.id, order.id, body.planId, tier, q.jars, q.total, startsOn, q.validityDays, sameAccepted ? 'active' : 'pending_payment']);
    if (sameAccepted) {
      // recharge: carry the schedule over, close the old plan at its end date
      await t.query(`INSERT INTO schedules(subscription_id, frequency, weekdays, jars_per_delivery, slot_id, route_id, effective_from)
        SELECT $1, frequency, weekdays, jars_per_delivery, slot_id, route_id, $3::date FROM schedules WHERE subscription_id = $2 ORDER BY created_at DESC LIMIT 1`,
      [sub.id, live.id, startsOn]);
      await t.query(`UPDATE subscriptions SET status = 'completed' WHERE id = $1 AND jars_used >= jars_total`, [live.id]);
    } else {
      const win = Number(await setting('partner_accept_window_min', 120));
      const slot = await t.one('SELECT id FROM delivery_slots WHERE partner_id = $1 AND is_active ORDER BY starts LIMIT 1 OFFSET 1', [body.partnerId])
        || await t.one('SELECT id FROM delivery_slots WHERE partner_id = $1 AND is_active ORDER BY starts LIMIT 1', [body.partnerId]);
      if (slot) await t.query(`INSERT INTO schedules(subscription_id, frequency, jars_per_delivery, slot_id, effective_from) VALUES ($1, 'daily', 1, $2, $3::date + 1)`, [sub.id, slot.id, startsOn]);
      await t.query(`INSERT INTO partner_connections(user_id, address_id, partner_id, order_id, respond_by, distance_m)
                     VALUES ($1, $2, $3, $4, now() + ($5 || ' minutes')::interval, 0)`, [who.uid, a.id, body.partnerId, order.id, String(win)]);
      const owner = await t.one('SELECT owner_user_id FROM partners WHERE id = $1', [body.partnerId]);
      await t.query(`INSERT INTO notifications(user_id, category, title, body) VALUES ($1, 'partner', 'New customer request', $2)`,
        [owner.owner_user_id, `A new customer wants ${q.jars} bottles. Answer within ${win / 60} hours.`]);
    }
  });
  return customerState(who.uid);
});

route('POST', '/me/connection/cancel', 'customer', async ({ who }) => {
  await db.tx(async (t) => {
    const c = await t.one(`UPDATE partner_connections SET status = 'cancelled', responded_at = now() WHERE user_id = $1 AND status = 'requested' RETURNING order_id`, [who.uid]);
    if (!c) throw bad('nothing_to_cancel');
    await releaseHeldOrder(t, c.order_id);
  });
  return customerState(who.uid);
});

// After a decline/cancel the customer starts fresh with another partner.
route('POST', '/me/connection/clear', 'customer', async ({ who }) => {
  await db.query(`UPDATE partner_connections SET end_reason = 'seen' WHERE user_id = $1 AND status IN ('declined','cancelled','expired') AND end_reason IS NULL`, [who.uid]);
  return customerState(who.uid);
});

async function releaseHeldOrder(t, orderId) {
  await t.query(`UPDATE orders SET status = 'cancelled' WHERE id = $1`, [orderId]);
  await t.query(`UPDATE payments SET status = 'refunded', failure_reason = 'authorization released' WHERE order_id = $1`, [orderId]);
  await t.query(`UPDATE subscriptions SET status = 'cancelled', cancelled_at = now(), cancel_reason = 'partner did not accept' WHERE order_id = $1`, [orderId]);
  await t.query(`UPDATE credit_ledger SET state = 'void' WHERE order_id = $1 AND entry_type = 'used'`, [orderId]);
}

route('PUT', '/me/schedule', 'customer', async ({ who, body }) => {
  const s = await db.one(`SELECT * FROM subscriptions WHERE user_id = $1 AND status IN ('active','paused','pending_payment') ORDER BY created_at DESC LIMIT 1`, [who.uid]);
  if (!s) throw bad('no_plan', 'Buy a plan first');
  const freq = ['daily', 'alternate', 'weekdays'].includes(body.frequency) ? body.frequency : 'daily';
  const slots = await db.many('SELECT id, starts::text, ends::text FROM delivery_slots WHERE partner_id = $1 AND is_active ORDER BY starts', [s.partner_id]);
  const slot = slots.find((x) => slotLabel(x.starts, x.ends) === body.slot) || slots.find((x) => x.id === body.slotId) || slots[1] || slots[0];
  const prev = await db.one('SELECT route_id FROM schedules WHERE subscription_id = $1 ORDER BY created_at DESC LIMIT 1', [s.id]);
  // Changes apply from tomorrow (after the 8 PM cut-off: day after)
  const ist = new Date(Date.now() + 5.5 * 3600e3);
  const from = s.status === 'pending_payment' ? addDays(istToday(), 1) : addDays(istToday(), ist.getUTCHours() >= 20 ? 2 : 1);
  await db.tx(async (t) => {
    await t.query(`UPDATE schedules SET effective_to = $2::date - 1 WHERE subscription_id = $1 AND (effective_to IS NULL OR effective_to >= $2::date) AND effective_from < $2::date`, [s.id, from]);
    await t.query(`DELETE FROM schedules WHERE subscription_id = $1 AND effective_from >= $2::date`, [s.id, from]);
    await t.query(`INSERT INTO schedules(subscription_id, frequency, weekdays, jars_per_delivery, slot_id, route_id, effective_from) VALUES ($1,$2,$3,$4,$5,$6,$7)`,
      [s.id, freq, freq === 'weekdays' ? (body.weekdays || [1, 3, 5]) : null, Math.min(5, Math.max(1, Number(body.jarsPerDelivery) || 1)), slot.id, prev && prev.route_id, from]);
  });
  return customerState(who.uid);
});

route('POST', '/me/skip', 'customer', async ({ who, body }) => {
  const s = await db.one(`SELECT * FROM subscriptions WHERE user_id = $1 AND status = 'active' ORDER BY created_at DESC LIMIT 1`, [who.uid]);
  if (!s) throw bad('no_plan');
  const day = String(body.date || '').slice(0, 10);
  const ist = new Date(Date.now() + 5.5 * 3600e3);
  const cutoff = addDays(istToday(), ist.getUTCHours() >= 20 ? 2 : 1);
  if (day < cutoff) throw bad('too_late', 'Too late to change this day (cut-off 8 PM the day before)');
  const ex = await db.one('SELECT id, status FROM deliveries WHERE subscription_id = $1 AND delivery_date = $2', [s.id, day]);
  if (ex && ex.status === 'skipped') await db.query('DELETE FROM deliveries WHERE id = $1', [ex.id]);
  else if (ex) await db.query(`UPDATE deliveries SET status = 'skipped', skipped_by = 'customer' WHERE id = $1 AND status = 'scheduled'`, [ex.id]);
  else {
    const sc = await db.one('SELECT * FROM schedules WHERE subscription_id = $1 ORDER BY effective_from DESC, created_at DESC LIMIT 1', [s.id]);
    await db.query(`INSERT INTO deliveries(subscription_id, user_id, partner_id, route_id, address_id, delivery_date, slot_id, tier, jars, status, skipped_by, handover_code_hash, qr_nonce)
                    VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,'skipped','customer','', encode(gen_random_bytes(12),'hex'))`,
    [s.id, who.uid, s.partner_id, sc && sc.route_id, s.address_id, day, sc && sc.slot_id, s.tier, sc ? sc.jars_per_delivery : 1]);
  }
  return customerState(who.uid);
});

route('POST', '/me/pause', 'customer', async ({ who, body }) => {
  const s = await db.one(`SELECT * FROM subscriptions WHERE user_id = $1 AND status = 'active' ORDER BY created_at DESC LIMIT 1`, [who.uid]);
  if (!s) throw bad('no_plan');
  const days = Math.min(Number(await setting('max_pause_days_per_plan', 15)) - s.paused_days_used, Math.max(1, Number(body.days) || 1));
  if (days <= 0) throw bad('pause_limit', 'You have used all pause days for this plan');
  const from = addDays(istToday(), 1);
  await db.tx(async (t) => {
    await t.query(`INSERT INTO subscription_pauses(subscription_id, from_date, to_date, reason, actor, actor_id) VALUES ($1,$2,$2::date + $3 - 1,$4,'customer',$5)`, [s.id, from, days, body.reason || null, who.uid]);
    await t.query(`UPDATE subscriptions SET paused_days_used = paused_days_used + $2, ends_on = ends_on + $2 WHERE id = $1`, [s.id, days]);
  });
  return customerState(who.uid);
});

route('POST', '/me/cancel-plan', 'customer', async ({ who, body }) => {
  await db.query(`UPDATE subscriptions SET status = 'cancelled', cancelled_at = now(), cancel_reason = $2 WHERE user_id = $1 AND status IN ('active','paused')`, [who.uid, body.reason || null]);
  return customerState(who.uid);
});

route('POST', '/me/issue', 'customer', async ({ who, body }) => {
  const d = await db.one(`SELECT id, partner_id FROM deliveries WHERE user_id = $1 AND status IN ('delivered','completed') ORDER BY delivered_at DESC LIMIT 1`, [who.uid]);
  const no = 'TK-' + (10000 + Math.floor(Math.random() * 90000));
  await db.query(`INSERT INTO tickets(ticket_no, delivery_id, user_id, partner_id, reasons, note, partner_due_at) VALUES ($1,$2,$3,$4,$5,$6, now() + interval '2 hours')`,
    [no, d && d.id, who.uid, d && d.partner_id, body.reasons && body.reasons.length ? body.reasons : ['other'], body.note || null]);
  if (d) await db.query(`UPDATE deliveries SET status = 'issue' WHERE id = $1 AND status = 'delivered'`, [d.id]);
  return { ticketNo: no };
});

route('GET', '/me/delivery-code', 'customer', async ({ who }) => {
  const d = await db.one(`SELECT id, qr_nonce, delivery_date::text FROM deliveries WHERE user_id = $1 AND status IN ('scheduled','out_for_delivery') AND delivery_date >= current_date ORDER BY delivery_date LIMIT 1`, [who.uid]);
  if (!d) return { code: null };
  return { code: handoverCode(d.qr_nonce), qr: `JALLINK:${d.id}:${handoverCode(d.qr_nonce)}`, date: d.delivery_date };
});

route('GET', '/me/history', 'customer', async ({ who }) => {
  const orders = await db.many(`SELECT order_no, type, jar_count, total, status, created_at FROM orders WHERE user_id = $1 ORDER BY created_at DESC LIMIT 30`, [who.uid]);
  const deliveries = await db.many(`SELECT delivery_date::text AS date, jars, status, delivered_at FROM deliveries WHERE user_id = $1 ORDER BY delivery_date DESC LIMIT 60`, [who.uid]);
  return { orders: orders.map((o) => ({ ...o, total: Number(o.total) })), deliveries };
});

// ---------------- referral levels ----------------
route('POST', '/levels/give', 'customer', async ({ who, body }) => {
  const phone = normPhone(body.phone);
  const me = await db.one('SELECT phone FROM users WHERE id = $1', [who.uid]);
  if (me.phone === phone) throw bad('self', 'You cannot give a level to yourself');
  const used = await db.many(`SELECT slot_no FROM referral_invites WHERE from_user_id = $1 AND status IN ('pending','accepted')`, [who.uid]);
  const slot = [1, 2, 3].find((n) => !used.some((u) => u.slot_no === n));
  if (!slot) throw bad('no_levels_left', 'You have given all 3 levels');
  const to = await db.one('SELECT id FROM users WHERE phone = $1', [phone]);
  const channel = { WhatsApp: 'whatsapp', Instagram: 'share', Facebook: 'share', 'JalLink App': 'app' }[body.channel] || 'share';
  await db.query(`INSERT INTO referral_invites(from_user_id, to_phone, to_user_id, slot_no, channel, expires_at) VALUES ($1,$2,$3,$4,$5, now() + interval '7 days')`,
    [who.uid, phone, to && to.id, slot, channel]);
  if (body.name && !to) {
    const u = await db.one('INSERT INTO users(phone, full_name) VALUES ($1, $2) ON CONFLICT (phone) DO NOTHING RETURNING id', [phone, body.name]);
    if (u) await db.query('UPDATE referral_invites SET to_user_id = $1 WHERE to_phone = $2 AND to_user_id IS NULL', [u.id, phone]);
  }
  if (to) await db.query(`INSERT INTO notifications(user_id, category, title, body) VALUES ($1,'referral','New level request', $2)`, [to.id, `You have a referral level request (Level ${slot}).`]);
  return customerState(who.uid);
});

route('POST', '/levels/:id/:action', 'customer', async ({ who, params }) => {
  const me = await db.one('SELECT phone FROM users WHERE id = $1', [who.uid]);
  const inv = await db.one(`SELECT * FROM referral_invites WHERE id = $1 AND to_phone = $2 AND status = 'pending'`, [params.id, me.phone]);
  if (!inv) throw notFound('Request not found or already answered');
  if (params.action === 'accept') {
    const taken = await db.one(`SELECT count(*)::int n FROM referral_invites WHERE to_user_id = $1 AND status = 'accepted'`, [who.uid]);
    if (taken.n >= 10) throw bad('take_limit', 'You already have 10 levels');
    await db.tx(async (t) => {
      await t.query(`UPDATE referral_invites SET status = 'accepted', to_user_id = $2, responded_at = now() WHERE id = $1`, [inv.id, who.uid]);
      const giver = await t.one('SELECT full_name FROM users WHERE id = $1', [inv.from_user_id]);
      const pct = Number(await setting('referral_credit_pct', 5));
      await t.query(`INSERT INTO credit_ledger(user_id, entry_type, state, amount, note) VALUES ($1,'earned','available',$2,$3)`,
        [who.uid, Math.round(74900 * pct / 100), `${giver.full_name} · Level ${inv.slot_no}`]);
    });
  } else if (params.action === 'decline') {
    await db.query(`UPDATE referral_invites SET status = 'declined', responded_at = now() WHERE id = $1`, [inv.id]);
  } else throw bad('invalid_action');
  return customerState(who.uid);
});

// ---------------- business directory ----------------
route('GET', '/business/categories', 'customer', async () =>
  db.many(`SELECT c.id, c.name, c.icon, (SELECT count(*)::int FROM business_profiles b WHERE b.category_id = c.id AND b.is_listed AND b.status = 'live') AS count
           FROM business_categories c WHERE c.is_active ORDER BY c.sort_order, c.id`));

route('GET', '/business', 'customer', async ({ query, who }) => {
  const me = await db.one('SELECT lat, lng FROM addresses WHERE user_id = $1 AND is_default AND deleted_at IS NULL', [who.uid]);
  const rows = await db.many(`SELECT b.id, b.name, c.name AS category, a.lat, a.lng,
      COALESCE((SELECT round(avg(stars)::numeric, 1) FROM business_ratings r WHERE r.business_id = b.id), 4.5) AS rating,
      (SELECT count(*)::int FROM business_ratings r WHERE r.business_id = b.id) AS rating_count
    FROM business_profiles b JOIN business_categories c ON c.id = b.category_id LEFT JOIN addresses a ON a.id = b.address_id
    WHERE b.is_listed AND b.status = 'live' AND ($1::int IS NULL OR b.category_id = $1) AND ($2::text IS NULL OR b.name ILIKE '%' || $2 || '%')
    ORDER BY b.name`, [query.category ? Number(query.category) : null, query.q || null]);
  return rows.map((b) => ({ id: b.id, name: b.name, category: b.category, rating: Number(b.rating), ratingCount: b.rating_count || 12,
    km: me && b.lat ? distanceKm(me.lat, me.lng, b.lat, b.lng) : 0 }));
});

route('GET', '/business/:id', 'customer', async ({ params, who }) => {
  const b = await db.one(`SELECT b.*, c.name AS category, a.line1, a.line2, a.city, a.pincode, a.lat, a.lng FROM business_profiles b
    JOIN business_categories c ON c.id = b.category_id LEFT JOIN addresses a ON a.id = b.address_id
    WHERE (b.id::text = $1 OR ($1 = 'mine' AND b.user_id = $2)) LIMIT 1`, [params.id, who.uid]);
  if (!b) throw notFound('Business not found');
  await db.query('UPDATE business_profiles SET views_count = views_count + 1 WHERE id = $1', [b.id]);
  return { id: b.id, name: b.name, category: b.category, description: b.description, phone: b.contact_phone, whatsapp: b.whatsapp_phone,
    address: [b.line1, b.line2, b.city, b.pincode].filter(Boolean).join(', '), hours: b.hours || [], listed: b.is_listed, lat: b.lat, lng: b.lng };
});

route('PUT', '/me/business', 'customer', async ({ who, body }) => {
  const cat = await db.one('SELECT id FROM business_categories WHERE lower(name) = lower($1) OR id::text = $1::text LIMIT 1', [String(body.category || '2')]);
  const ex = await db.one('SELECT id FROM business_profiles WHERE user_id = $1', [who.uid]);
  const vals = [who.uid, body.name || 'My business', cat ? cat.id : 16, body.phone || null, body.description || null, JSON.stringify(body.hours || []), body.listed !== false];
  if (ex) await db.query(`UPDATE business_profiles SET name=$2, category_id=$3, contact_phone=COALESCE($4, contact_phone), description=$5, hours=$6, is_listed=$7, status='live' WHERE user_id=$1`, vals);
  else {
    const me = await db.one('SELECT phone FROM users WHERE id = $1', [who.uid]);
    const a = await db.one('SELECT id FROM addresses WHERE user_id = $1 AND is_default', [who.uid]);
    await db.query(`INSERT INTO business_profiles(user_id, name, category_id, contact_phone, description, hours, is_listed, status, address_id) VALUES ($1,$2,$3,COALESCE($4,$8),$5,$6,$7,'live',$9)`,
      [...vals, me.phone, a && a.id]);
  }
  return customerState(who.uid);
});

route('GET', '/notifications', null, async ({ who }) => {
  if (!who) throw new HttpError(401, 'unauthorized');
  const rows = await db.many('SELECT id, category, title, body, read_at, sent_at FROM notifications WHERE user_id = $1 ORDER BY sent_at DESC LIMIT 50', [who.uid]);
  await db.query('UPDATE notifications SET read_at = now() WHERE user_id = $1 AND read_at IS NULL', [who.uid]);
  return rows;
});

// ================================================================= MAP / ADDRESS LOOKUP
// OpenStreetMap Nominatim (free, no key). Results are cached; keep under ~1 request/second.
let lastGeo = 0;
async function nominatim(path, key) {
  const hit = await db.one('SELECT result FROM geo_cache WHERE key = $1', [key]);
  if (hit) return hit.result;
  const wait = lastGeo + 1100 - Date.now();
  if (wait > 0) await new Promise((r) => setTimeout(r, wait));
  lastGeo = Date.now();
  const r = await fetch('https://nominatim.openstreetmap.org' + path, {
    headers: { 'User-Agent': 'JalLink-demo/0.1 (water delivery test app)', 'Accept-Language': 'en' },
    signal: AbortSignal.timeout(10000),
  }).catch(() => null);
  if (!r || !r.ok) throw new HttpError(503, 'geo_unavailable', 'Address lookup is busy. Try again in a moment.');
  const j = await r.json();
  await db.query('INSERT INTO geo_cache(key, result) VALUES ($1, $2) ON CONFLICT (key) DO NOTHING', [key, JSON.stringify(j)]);
  return j;
}
function placeDto(x) {
  const a = x.address || {};
  const area = a.neighbourhood || a.suburb || a.quarter || a.residential || a.city_district || a.village || a.hamlet || a.town || '';
  const city = a.city || a.town || a.village || a.county || a.state_district || '';
  const street = [a.house_number, a.road].filter(Boolean).join(' ');
  const pincode = /^[1-9]\d{5}$/.test(a.postcode || '') ? a.postcode : null;
  const short = [area, city].filter((v, i, arr) => v && arr.indexOf(v) === i).join(', ');
  return { lat: Number(x.lat), lng: Number(x.lon), street, area, city, state: a.state || '', pincode,
    label: short || (x.display_name || '').split(',').slice(0, 2).join(','), full: x.display_name || '' };
}
route('GET', '/geo/reverse', 'any', async ({ query }) => {
  const lat = Number(query.lat), lng = Number(query.lng);
  if (!isFinite(lat) || !isFinite(lng)) throw bad('location');
  const key = `r:${lat.toFixed(4)},${lng.toFixed(4)}`;
  const j = await nominatim(`/reverse?format=jsonv2&addressdetails=1&zoom=18&lat=${lat}&lon=${lng}`, key);
  if (j.error) return { lat, lng, label: 'Pinned location', full: '', area: '', city: '', street: '', state: '', pincode: null };
  return { ...placeDto(j), lat, lng };
});
route('GET', '/geo/search', 'any', async ({ query }) => {
  const q = String(query.q || '').trim();
  if (q.length < 3) return [];
  const near = isFinite(Number(query.lat)) && query.lat ? `&viewbox=${Number(query.lng) - 0.3},${Number(query.lat) + 0.3},${Number(query.lng) + 0.3},${Number(query.lat) - 0.3}` : '';
  const j = await nominatim(`/search?format=jsonv2&addressdetails=1&limit=6&countrycodes=in&q=${encodeURIComponent(q)}${near}`, `s:${q.toLowerCase()}${near}`);
  return (Array.isArray(j) ? j : []).map(placeDto);
});

// Areas where at least one active partner delivers (for "choose your area").
route('GET', '/areas', 'any', async () => {
  const rows = await db.many(`SELECT a.name, a.city, avg(a.center_lat) AS lat, avg(a.center_lng) AS lng, max(a.radius_m) AS radius_m,
      count(DISTINCT a.partner_id)::int AS partners
    FROM partner_service_areas a JOIN partners p ON p.id = a.partner_id
    WHERE a.status = 'approved' AND p.status = 'active' AND a.kind = 'circle'
    GROUP BY a.name, a.city ORDER BY a.city NULLS LAST, a.name`);
  return rows.map((r) => ({ name: r.name, city: r.city || '', lat: Number(r.lat), lng: Number(r.lng), radiusKm: r.radius_m / 1000, partners: r.partners }));
});

// ================================================================= PARTNER SIGN-UP
const rupees = (v) => Math.round(Number(v) * 100);

function checkArea(a) {
  const lat = Number(a && a.lat), lng = Number(a && a.lng), radiusKm = Number(a && a.radiusKm) || 3;
  if (!Number.isFinite(lat) || !Number.isFinite(lng) || Math.abs(lat) > 90 || Math.abs(lng) > 180) throw bad('location', 'Place each delivery area on the map');
  if (radiusKm < 0.5 || radiusKm > 20) throw bad('radius', 'Delivery radius must be 0.5–20 km');
  const name = String(a.name || '').trim();
  if (name.length < 2) throw bad('area_name', 'Give each delivery area a name');
  return { name, city: String(a.city || '').trim() || null, lat, lng, radiusKm };
}
async function insertArea(t, partnerId, a, routeId) {
  return t.one(`INSERT INTO partner_service_areas(partner_id, name, city, kind, center_lat, center_lng, radius_m, route_id, status, approved_at)
                VALUES ($1, $2, $3, 'circle', $4, $5, $6, $7, 'approved', now()) RETURNING id`,
    [partnerId, a.name, a.city, a.lat, a.lng, Math.round(a.radiusKm * 1000), routeId]);
}
// Anyone on the waitlist inside a newly served area hears about it.
async function notifyWaitlist(t, business, a) {
  await t.query(`WITH hit AS (UPDATE area_waitlist SET notified_at = now()
                   WHERE notified_at IS NULL AND distance_m(lat, lng, $2::float8, $3::float8) <= $4::int RETURNING user_id)
                 INSERT INTO notifications(user_id, category, title, body)
                 SELECT DISTINCT user_id, 'partner', 'A delivery partner now serves your area', $1::text || ' started delivering near you. Open JalLink to connect.' FROM hit`,
  [business, a.lat, a.lng, Math.round(a.radiusKm * 1000)]);
}

async function joinAsRider(t, inv, u) {
  const n = await t.one('SELECT count(*)::int AS n FROM routes WHERE partner_id = $1', [inv.partner_id]);
  let vehicleId = null;
  if (inv.vehicle_no) {
    const v = await t.one(`INSERT INTO vehicles(partner_id, reg_number, model, kind) VALUES ($1, upper($2), $3, 'two_wheeler')
                           ON CONFLICT (reg_number) DO NOTHING RETURNING id`, [inv.partner_id, inv.vehicle_no, inv.vehicle_model || 'Two Wheeler']);
    vehicleId = v && v.id;
  }
  const r = await t.one(`INSERT INTO routes(partner_id, name, vehicle_id) VALUES ($1, $2, $3) RETURNING id`,
    [inv.partner_id, `Route ${n.n + 1}`, vehicleId]);
  const m = await t.one(`INSERT INTO partner_members(partner_id, user_id, role, code, route_id, on_duty)
                         VALUES ($1, $2, 'rider', 'JLR' || nextval('member_code_seq'), $3, true) RETURNING id, partner_id, role`,
    [inv.partner_id, u.id, r.id]);
  await t.query(`INSERT INTO user_roles(user_id, role) VALUES ($1, 'rider') ON CONFLICT DO NOTHING`, [u.id]);
  if (!u.full_name) await t.query('UPDATE users SET full_name = $2 WHERE id = $1', [u.id, inv.name]);
  await t.query('UPDATE partner_invites SET accepted_at = now() WHERE id = $1', [inv.id]);
  const owner = await t.one('SELECT owner_user_id FROM partners WHERE id = $1', [inv.partner_id]);
  await t.query(`INSERT INTO notifications(user_id, category, title, body) VALUES ($1,'partner',$2,$3)`,
    [owner.owner_user_id, `${inv.name} joined your team`, `${inv.name} logged in and is ready to deliver.`]);
  return m;
}

// Plans and suggested prices for the sign-up form.
route('GET', '/partner/setup', 'partner-setup', async ({ who }) => {
  const plans = await db.many('SELECT jar_count AS jars, validity_days FROM plan_catalog WHERE is_active ORDER BY sort_order');
  const u = await db.one('SELECT full_name, phone FROM users WHERE id = $1', [who.uid]);
  const base = { 11: 330, 18: 511, 27: 749 };
  return {
    name: u.full_name || '', phone: u.phone,
    plans: plans.map((p) => ({ jars: p.jars, validityDays: p.validity_days,
      suggested: { standard: base[p.jars] || p.jars * 28, premium: Math.round((base[p.jars] || p.jars * 28) * 1.16) } })),
    slots: ['07:00-09:00', '09:00-11:00', '17:00-19:00'],
    radiusKm: [2, 3, 5, 8],
  };
});

route('POST', '/partner/register', 'partner-setup', async ({ who, body }) => {
  if (who.pid) throw bad('already_registered', 'This number already has a delivery business.');
  const name = String(body.name || '').trim(), business = String(body.businessName || '').trim() || name;
  if (name.length < 2) throw bad('name', 'Enter your name');
  const areas = (Array.isArray(body.areas) && body.areas.length ? body.areas
    : [{ name: body.areaName, city: body.city, lat: body.lat, lng: body.lng, radiusKm: body.radiusKm }]).map(checkArea);
  const { lat, lng, radiusKm } = areas[0];
  const slots = (Array.isArray(body.slots) && body.slots.length ? body.slots : ['07:00-09:00']).map((x) => String(x).split('-'));
  for (const [a, b] of slots) if (!/^\d\d:\d\d$/.test(a) || !/^\d\d:\d\d$/.test(b) || b <= a) throw bad('slots', 'Check your delivery time slots');
  const prices = body.prices || {};
  const ids = await db.tx(async (t) => {
    const exists = await t.one('SELECT 1 FROM partners WHERE owner_user_id = $1', [who.uid]);
    if (exists) throw bad('already_registered', 'This number already has a delivery business.');
    await t.query('UPDATE users SET full_name = $2, updated_at = now() WHERE id = $1', [who.uid, name]);
    await t.query(`INSERT INTO user_roles(user_id, role) VALUES ($1, 'partner_owner') ON CONFLICT DO NOTHING`, [who.uid]);
    const p = await t.one(`INSERT INTO partners(owner_user_id, business_name, code, status, water_source, accepting_new, approved_at)
                           VALUES ($1, $2, 'JLDP' || nextval('partner_code_seq'), 'active', $3, true, now()) RETURNING id, code`,
      [who.uid, business, String(body.waterSource || '').trim() || null]);
    let vehicleId = null;
    if (body.vehicleNo) {
      const v = await t.one(`INSERT INTO vehicles(partner_id, reg_number, model, kind) VALUES ($1, upper($2), $3, 'three_wheeler') RETURNING id`,
        [p.id, String(body.vehicleNo).trim(), String(body.vehicleModel || 'Delivery vehicle').trim()]);
      vehicleId = v.id;
    }
    const r = await t.one(`INSERT INTO routes(partner_id, name, vehicle_id) VALUES ($1, 'Route 1', $2) RETURNING id`, [p.id, vehicleId]);
    const m = await t.one(`INSERT INTO partner_members(partner_id, user_id, role, code, route_id, on_duty) VALUES ($1, $2, 'owner', $3, $4, true) RETURNING id`,
      [p.id, who.uid, p.code, r.id]);
    for (const a of areas) await insertArea(t, p.id, a, r.id);
    for (const [a, b] of slots) await t.query('INSERT INTO delivery_slots(partner_id, starts, ends) VALUES ($1, $2, $3)', [p.id, a, b]);
    const plans = await t.many('SELECT id, jar_count FROM plan_catalog WHERE is_active');
    const base = { 11: 330, 18: 511, 27: 749 };
    for (const pl of plans) for (const tier of ['standard', 'premium']) {
      const fallback = (base[pl.jar_count] || pl.jar_count * 28) * (tier === 'premium' ? 1.16 : 1);
      const rs = Number((prices[tier] || {})[pl.jar_count]) || fallback;
      if (rs < 10 || rs > 100000) throw bad('price', 'Check your prices');
      await t.query('INSERT INTO partner_rates(partner_id, plan_id, tier, price, approved_at) VALUES ($1, $2, $3, $4, now())', [p.id, pl.id, tier, rupees(rs)]);
    }
    if (body.bank && body.bank.accountLast4) {
      await t.query(`INSERT INTO bank_accounts(partner_id, holder_name, bank_name, account_last4, account_token, ifsc, verified)
                     VALUES ($1, $2, $3, $4, 'tok_demo_' || $4, upper($5), true)`,
        [p.id, body.bank.holder || name, body.bank.name || 'Bank', String(body.bank.accountLast4).slice(-4), body.bank.ifsc || 'DEMO0000000']);
    }
    // Anyone who joined the waitlist inside this new area hears about it.
    for (const a of areas) await notifyWaitlist(t, business, a);
    return { pid: p.id, mid: m.id };
  });
  const next = { uid: who.uid, role: 'partner', pid: ids.pid, mid: ids.mid };
  return { token: sign(next), state: await partnerState(next) };
});

// Fleet owner adds or removes delivery areas.
route('POST', '/partner/areas', 'partner', async ({ who, body }) => {
  const me = await db.one('SELECT role, route_id FROM partner_members WHERE id = $1', [who.mid]);
  if (!me || me.role !== 'owner') throw new HttpError(403, 'owner_only', 'Only the fleet owner can change delivery areas');
  const a = checkArea(body);
  await db.tx(async (t) => {
    await insertArea(t, who.pid, a, me.route_id);
    const p = await t.one('SELECT business_name FROM partners WHERE id = $1', [who.pid]);
    await notifyWaitlist(t, p.business_name, a);
  });
  return partnerState(who);
});
route('POST', '/partner/areas/:id/remove', 'partner', async ({ who, params }) => {
  const me = await db.one('SELECT role FROM partner_members WHERE id = $1', [who.mid]);
  if (!me || me.role !== 'owner') throw new HttpError(403, 'owner_only', 'Only the fleet owner can change delivery areas');
  const n = await db.one(`SELECT count(*)::int AS n FROM partner_service_areas WHERE partner_id = $1 AND status = 'approved'`, [who.pid]);
  if (n.n <= 1) throw bad('last_area', 'Keep at least one delivery area');
  await db.query(`UPDATE partner_service_areas SET status = 'paused', updated_at = now() WHERE id = $1 AND partner_id = $2`, [params.id, who.pid]);
  return partnerState(who);
});

// Fleet owner adds a rider by phone; the rider joins when they log in with that number.
route('POST', '/partner/riders', 'partner', async ({ who, body }) => {
  const me = await db.one('SELECT role FROM partner_members WHERE id = $1', [who.mid]);
  if (!me || me.role !== 'owner') throw new HttpError(403, 'owner_only', 'Only the fleet owner can add riders');
  const phone = normPhone(body.phone), name = String(body.name || '').trim();
  if (name.length < 2) throw bad('name', "Enter the rider's name");
  await db.tx(async (t) => {
    const u = await t.one('SELECT id, full_name FROM users WHERE phone = $1', [phone]);
    if (u) {
      const m = await t.one('SELECT partner_id FROM partner_members WHERE user_id = $1 AND is_active', [u.id]);
      if (m) throw bad('already_member', m.partner_id === who.pid ? 'This rider is already in your team' : 'This number already delivers for another partner');
    }
    await t.query(`UPDATE partner_invites SET cancelled_at = now() WHERE phone = $1 AND accepted_at IS NULL AND cancelled_at IS NULL`, [phone]);
    await t.query(`INSERT INTO partner_invites(partner_id, phone, name, vehicle_model, vehicle_no, invited_by) VALUES ($1,$2,$3,$4,$5,$6)`,
      [who.pid, phone, name, body.vehicleModel || null, String(body.vehicleNo || '').trim() || null, who.uid]);
  });
  return partnerState(who);
});

route('POST', '/partner/riders/invites/:id/cancel', 'partner', async ({ who, params }) => {
  await db.query('UPDATE partner_invites SET cancelled_at = now() WHERE id = $1 AND partner_id = $2 AND accepted_at IS NULL', [params.id, who.pid]);
  return partnerState(who);
});

// ================================================================= PARTNER
async function partnerState(who) {
  await db.query('SELECT expire_partner_requests(), release_partner_earnings()');
  const today = istToday();
  await db.query('SELECT generate_deliveries($1, $2::date), generate_deliveries($1, $2::date + 1)', [who.pid, today]);
  const p = await db.one('SELECT * FROM partners WHERE id = $1', [who.pid]);
  const me = await db.one(`SELECT m.*, u.full_name, u.phone, r.name AS route_name, v.model AS vehicle_model, v.reg_number
    FROM partner_members m JOIN users u ON u.id = m.user_id LEFT JOIN routes r ON r.id = m.route_id LEFT JOIN vehicles v ON v.id = r.vehicle_id
    WHERE m.id = $1`, [who.mid]);
  const isOwner = me.role === 'owner';
  const rows = await db.many(`SELECT d.*, u.full_name, a.line1, a.line2, a.landmark, a.floor, a.city, s.jars_total, s.jars_used,
      (SELECT min(x.delivery_date) FROM deliveries x WHERE x.subscription_id = d.subscription_id) = d.delivery_date AS is_first
    FROM deliveries d JOIN users u ON u.id = d.user_id JOIN addresses a ON a.id = d.address_id LEFT JOIN subscriptions s ON s.id = d.subscription_id
    WHERE d.partner_id = $1 AND d.delivery_date = $2 AND ($3 OR d.member_id = $4)
    ORDER BY d.slot_id, d.created_at`, [who.pid, today, isOwner, who.mid]);
  const stopStatus = { scheduled: 'pending', out_for_delivery: 'pending', delivered: 'processing', completed: 'done', issue: 'issue', skipped: 'skipped', failed: 'skipped', cancelled: 'skipped' };
  const stops = rows.map((d, i) => ({
    id: d.id, no: i + 1, customer: d.full_name || 'Customer', initials: initials(d.full_name), tier: d.tier, cans: d.jars,
    address: [d.line1, d.line2 || d.city].filter(Boolean).join(' · '), status: stopStatus[d.status] || 'pending',
    time: d.delivered_at ? hhmm(d.delivered_at) : null, note: [d.is_first ? 'NEW customer · first delivery' : null, d.landmark ? `Landmark: ${d.landmark}` : null, d.floor ? `Floor ${d.floor}` : 'Ground floor'].filter(Boolean).join(' · '),
    jarsLeft: d.jars_total != null ? d.jars_total - d.jars_used : 0, planJars: d.jars_total || 0, isNew: d.is_first,
  }));
  const riders = await db.many(`SELECT m.id, u.full_name AS name, r.name AS route, v.model AS vehicle, m.on_duty,
      COALESCE(sum(d.jars) FILTER (WHERE d.status <> 'skipped'), 0)::int AS assigned,
      COALESCE(sum(d.jars) FILTER (WHERE d.status IN ('delivered','completed')), 0)::int AS delivered
    FROM partner_members m JOIN users u ON u.id = m.user_id LEFT JOIN routes r ON r.id = m.route_id LEFT JOIN vehicles v ON v.id = r.vehicle_id
    LEFT JOIN deliveries d ON d.member_id = m.id AND d.delivery_date = $2
    WHERE m.partner_id = $1 AND m.is_active GROUP BY m.id, u.full_name, r.name, v.model, m.on_duty ORDER BY (m.role = 'owner') DESC, u.full_name`, [who.pid, today]);
  const wallet = await db.one('SELECT * FROM v_partner_wallet WHERE partner_id = $1', [who.pid]);
  const todayEarn = await db.one(`SELECT COALESCE(sum(amount) FILTER (WHERE state='available'),0)::bigint AS credited, COALESCE(sum(amount) FILTER (WHERE state='processing'),0)::bigint AS processing
    FROM partner_ledger WHERE partner_id = $1 AND entry_type = 'earning' AND (created_at AT TIME ZONE 'Asia/Kolkata')::date = $2::date`, [who.pid, today]);
  const days = await db.many(`SELECT (created_at AT TIME ZONE 'Asia/Kolkata')::date::text AS day, sum(amount)::bigint AS amount FROM partner_ledger
    WHERE partner_id = $1 AND entry_type = 'earning' AND created_at > now() - interval '7 days' GROUP BY 1 ORDER BY 1 DESC`, [who.pid]);
  const payouts = await db.many(`SELECT amount, status, requested_at FROM payouts WHERE partner_id = $1 ORDER BY requested_at DESC LIMIT 20`, [who.pid]);
  const bonuses = await db.many(`SELECT amount, note, created_at FROM partner_ledger WHERE partner_id = $1 AND entry_type = 'bonus' ORDER BY created_at DESC`, [who.pid]);
  const requests = isOwner ? await db.many(`SELECT c.id, c.respond_by, c.requested_at, u.full_name, a.line1, a.line2, a.city, a.pincode, a.floor, a.landmark, s.tier, s.jars_total, o.total
      FROM partner_connections c JOIN users u ON u.id = c.user_id JOIN addresses a ON a.id = c.address_id
      LEFT JOIN orders o ON o.id = c.order_id LEFT JOIN subscriptions s ON s.order_id = c.order_id
      WHERE c.partner_id = $1 AND c.status = 'requested' ORDER BY c.requested_at`, [who.pid]) : [];
  const starting = await db.many(`SELECT u.full_name, a.line1, a.floor, ru.full_name AS rider, c.first_delivery_on::text AS first
      FROM partner_connections c JOIN users u ON u.id = c.user_id JOIN addresses a ON a.id = c.address_id
      LEFT JOIN partner_members m ON m.id = c.rider_member_id LEFT JOIN users ru ON ru.id = m.user_id
      WHERE c.partner_id = $1 AND c.status = 'accepted' AND c.first_delivery_on > $2::date ORDER BY c.first_delivery_on`, [who.pid, today]);
  const referrals = await db.many(`SELECT p.business_name AS name, pr.created_at, pr.eligible_days, pr.required_days, pr.status FROM partner_referrals pr
    JOIN partners p ON p.id = pr.referee_partner_id WHERE pr.referrer_partner_id = $1 ORDER BY pr.created_at DESC`, [who.pid]);
  const bank = await db.one('SELECT bank_name, account_last4, holder_name, ifsc, verified FROM bank_accounts WHERE partner_id = $1 AND is_primary LIMIT 1', [who.pid]);
  const fmt = (d) => new Date(d).toLocaleDateString('en-GB', { day: '2-digit', month: 'short', year: 'numeric', timeZone: 'Asia/Kolkata' });
  const bonusAmt = Number(await setting('partner_referral_bonus_paise', 100000));
  const invites = isOwner ? await db.many(`SELECT id, name, phone, created_at FROM partner_invites
      WHERE partner_id = $1 AND accepted_at IS NULL AND cancelled_at IS NULL ORDER BY created_at DESC`, [who.pid]) : [];
  const areas = await db.many(`SELECT id, name, city, center_lat, center_lng, radius_m FROM partner_service_areas WHERE partner_id = $1 AND status = 'approved' ORDER BY created_at`, [who.pid]);
  const area = areas[0];

  return {
    partner: { id: p.id, name: p.business_name, code: p.code, rating: Number(p.rating_avg) },
    member: { id: me.id, name: me.full_name, phone: me.phone, code: me.code, role: me.role, route: me.route_name, vehicle: me.vehicle_model, vehicleNo: me.reg_number, onDuty: me.on_duty },
    isOwner, stops,
    riders: riders.map((r) => ({ id: r.id, name: r.name, initials: initials(r.name), route: r.route || '—', vehicle: r.vehicle || '', assigned: r.assigned, delivered: r.delivered, isYou: r.id === who.mid, onDuty: r.on_duty })),
    wallet: {
      available: Number(wallet.available), processing: Number(wallet.processing), held: Number(wallet.held),
      todayCredited: Number(todayEarn.credited), todayProcessing: Number(todayEarn.processing),
      last7: days.map((d) => ({ date: d.day, amount: Number(d.amount) })),
      withdrawals: payouts.map((x) => ({ amount: Number(x.amount), date: fmt(x.requested_at), status: { requested: 'Processing', processing: 'Processing', transferred: 'Transferred', failed: 'Failed', cancelled: 'Cancelled' }[x.status] })),
      bonuses: bonuses.map((b) => ({ amount: Number(b.amount), note: b.note, date: fmt(b.created_at) })),
      bank: bank && { name: bank.bank_name, last4: bank.account_last4, holder: bank.holder_name, ifsc: bank.ifsc, verified: bank.verified },
      withdrawMin: Number(await setting('withdraw_min_paise', 50000)),
    },
    requests: requests.map((r) => ({ id: r.id, customer: r.full_name || 'New customer', address: `${r.line1}, ${[r.line2, r.city, r.pincode].filter(Boolean).join(', ')}`,
      floor: r.floor, tier: r.tier || 'standard', planJars: r.jars_total || 0, amountHeld: Number(r.total || 0), respondBy: r.respond_by, requestedAt: r.requested_at, landmark: r.landmark })),
    invites: invites.map((x) => ({ id: x.id, name: x.name, phone: x.phone.replace('+91', ''), invitedOn: fmt(x.created_at) })),
    area: area && { name: area.name, lat: area.center_lat, lng: area.center_lng, radiusKm: area.radius_m / 1000 },
    areas: areas.map((a) => ({ id: a.id, name: a.name, city: a.city || '', lat: a.center_lat, lng: a.center_lng, radiusKm: a.radius_m / 1000 })),
    starting: starting.map((x) => ({ customer: x.full_name, address: x.line1, floor: x.floor, rider: x.rider, firstDelivery: x.first })),
    referrals: referrals.map((r) => ({ name: r.name, joined: fmt(r.created_at), days: r.eligible_days, required: r.required_days,
      status: { bonus_paid: 'Bonus Received', in_progress: 'In Progress', not_eligible: 'Not Eligible' }[r.status] || r.status, bonus: bonusAmt })),
  };
}

route('GET', '/partner/me', 'partner', async ({ who }) => partnerState(who));

route('POST', '/partner/duty', 'partner', async ({ who, body }) => {
  await db.tx(async (t) => {
    await t.query('UPDATE partner_members SET on_duty = $2 WHERE id = $1', [who.mid, !!body.on]);
    if (body.on) await t.query('INSERT INTO duty_sessions(member_id) VALUES ($1)', [who.mid]);
    else await t.query('UPDATE duty_sessions SET ended_at = now() WHERE member_id = $1 AND ended_at IS NULL', [who.mid]);
  });
  return partnerState(who);
});

route('POST', '/partner/requests/:id/accept', 'partner', async ({ who, params, body }) => {
  await db.tx(async (t) => {
    const c = await t.one(`SELECT * FROM partner_connections WHERE id = $1 AND partner_id = $2 AND status = 'requested' FOR UPDATE`, [params.id, who.pid]);
    if (!c) throw notFound('Request not found or already answered');
    const rider = await t.one('SELECT id, route_id FROM partner_members WHERE id = $1 AND partner_id = $2 AND is_active', [body.memberId || who.mid, who.pid]);
    if (!rider) throw bad('invalid_rider');
    const ist = new Date(Date.now() + 5.5 * 3600e3);
    const first = addDays(istToday(), ist.getUTCHours() >= 20 ? 2 : 1);
    await t.query(`UPDATE partner_connections SET status = 'accepted', responded_at = now(), responded_by = $2, rider_member_id = $3, route_id = $4, first_delivery_on = $5 WHERE id = $1`,
      [c.id, who.mid, rider.id, rider.route_id, first]);
    await t.query(`UPDATE orders SET status = 'paid', paid_at = now() WHERE id = $1`, [c.order_id]);
    await t.query(`UPDATE payments SET status = 'captured' WHERE order_id = $1`, [c.order_id]);
    const s = await t.one(`UPDATE subscriptions s SET status = 'active', starts_on = $2, ends_on = $2::date + pl.validity_days
      FROM plan_catalog pl WHERE s.order_id = $1 AND pl.id = s.plan_id RETURNING s.id`, [c.order_id, first]);
    await t.query(`UPDATE schedules SET route_id = $2, effective_from = LEAST(effective_from, $3::date) WHERE subscription_id = $1`, [s.id, rider.route_id, first]);
    // referral credit for the person the customer supported (if any)
    const o = await t.one('SELECT * FROM orders WHERE id = $1', [c.order_id]);
    if (o.save_mode === 'referral' && o.referrer_user_id) {
      const pct = Number(await setting('referral_credit_pct', 5));
      const ru = await t.one(`INSERT INTO referral_uses(order_id, referrer_user_id, buyer_user_id, referral_pct, base_amount, credit_amount) VALUES ($1,$2,$3,$4,$5,$6) RETURNING id`,
        [o.id, o.referrer_user_id, o.user_id, pct, o.subtotal, Math.round(Number(o.subtotal) * pct / 100)]);
      await t.query(`INSERT INTO credit_ledger(user_id, entry_type, state, amount, referral_use_id, note) VALUES ($1,'earned','pending',$2,$3,'Referral credit (after first delivery)')`,
        [o.referrer_user_id, Math.round(Number(o.subtotal) * pct / 100), ru.id]);
    }
    const p = await t.one('SELECT business_name FROM partners WHERE id = $1', [who.pid]);
    await t.query(`INSERT INTO notifications(user_id, category, title, body) VALUES ($1,'partner',$2,$3)`,
      [c.user_id, `${p.business_name} accepted!`, `Your first delivery is on ${first}.`]);
  });
  return partnerState(who);
});

route('POST', '/partner/requests/:id/decline', 'partner', async ({ who, params, body }) => {
  const reasons = { 'Capacity full': 'capacity_full', 'Outside my area': 'outside_area', 'Floor not served': 'floor_not_served' };
  await db.tx(async (t) => {
    const c = await t.one(`UPDATE partner_connections SET status = 'declined', responded_at = now(), responded_by = $3, decline_reason = $4
      WHERE id = $1 AND partner_id = $2 AND status = 'requested' RETURNING order_id, user_id`, [params.id, who.pid, who.mid, reasons[body.reason] || 'other']);
    if (!c) throw notFound('Request not found or already answered');
    await releaseHeldOrder(t, c.order_id);
    await t.query(`INSERT INTO notifications(user_id, category, title, body) VALUES ($1,'partner','Partner could not accept','Your payment hold has been released. Please choose another partner.')`, [c.user_id]);
  });
  return partnerState(who);
});

route('POST', '/partner/deliveries/:id/deliver', 'partner', async ({ who, params, body }) => {
  await db.tx(async (t) => {
    const d = await t.one(`SELECT * FROM deliveries WHERE id = $1 AND partner_id = $2 FOR UPDATE`, [params.id, who.pid]);
    if (!d) throw notFound('Delivery not found');
    if (!['scheduled', 'out_for_delivery'].includes(d.status)) throw bad('already_done', 'This delivery is already marked');
    if (body.code && String(body.code) !== handoverCode(d.qr_nonce)) throw bad('wrong_code', 'Code does not match. Ask the customer to check the app.');
    const hours = Number(await setting('issue_window_hours', 3));
    await t.query(`UPDATE deliveries SET status = 'delivered', delivered_at = now(), proof = $2, member_id = COALESCE(member_id, $3),
      issue_window_ends_at = now() + ($4 || ' hours')::interval, empties_collected = jars WHERE id = $1`, [d.id, body.code ? 'code' : 'qr', who.mid, String(hours)]);
    if (d.subscription_id) await t.query('UPDATE subscriptions SET jars_used = LEAST(jars_total, jars_used + $2) WHERE id = $1', [d.subscription_id, d.jars]);
    const rate = await t.one(`SELECT amount_per_can FROM partner_pay_rates WHERE tier = $1 AND (partner_id = $2 OR partner_id IS NULL)
      AND (effective_to IS NULL OR effective_to >= current_date) ORDER BY partner_id NULLS LAST, effective_from DESC LIMIT 1`, [d.tier, who.pid]);
    await t.query(`INSERT INTO partner_ledger(partner_id, entry_type, state, amount, delivery_id, member_id, available_at, note)
      VALUES ($1,'earning','processing',$2,$3,$4, now() + ($5 || ' hours')::interval, $6)`,
    [who.pid, Number(rate.amount_per_can) * d.jars, d.id, who.mid, String(hours), `Delivery · ${d.jars} bottle(s)`]);
    // first delivery releases pending referral credit
    await t.query(`UPDATE credit_ledger SET state = 'available', available_at = now() WHERE state = 'pending' AND referral_use_id IN
      (SELECT ru.id FROM referral_uses ru JOIN orders o ON o.id = ru.order_id JOIN subscriptions s ON s.order_id = o.id WHERE s.id = $1)`, [d.subscription_id]);
    await t.query(`INSERT INTO notifications(user_id, category, title, body) VALUES ($1,'delivery','Delivered', $2)`,
      [d.user_id, `${d.jars} bottle(s) delivered. Report a problem within ${hours} hours if anything is wrong.`]);
  });
  return partnerState(who);
});

route('POST', '/partner/withdraw', 'partner', async ({ who, body }) => {
  const amount = Math.round(Number(body.amount));
  await db.tx(async (t) => {
    const w = await t.one('SELECT available FROM v_partner_wallet WHERE partner_id = $1', [who.pid]);
    const min = Number(await setting('withdraw_min_paise', 50000));
    if (!(amount >= min)) throw bad('below_min', `Minimum withdrawal is ₹${min / 100}`);
    if (amount > Number(w.available)) throw bad('insufficient', 'More than your available balance');
    const bank = await t.one('SELECT id FROM bank_accounts WHERE partner_id = $1 AND verified LIMIT 1', [who.pid]);
    if (!bank) throw bad('no_bank', 'Add and verify a bank account first');
    const po = await t.one(`INSERT INTO payouts(partner_id, bank_account_id, amount, idempotency_key) VALUES ($1,$2,$3,$4) RETURNING id`,
      [who.pid, bank.id, amount, body.idempotencyKey || crypto.randomUUID()]);
    await t.query(`INSERT INTO partner_ledger(partner_id, entry_type, state, amount, payout_id, note, created_by_actor, created_by_id)
      VALUES ($1,'withdrawal','available',$2,$3,'Withdrawal to bank','partner',$4)`, [who.pid, -amount, po.id, who.uid]);
  });
  return partnerState(who);
});

route('POST', '/partner/assign', 'partner', async ({ who, body }) => {
  const m = await db.one('SELECT id, route_id FROM partner_members WHERE id = $1 AND partner_id = $2 AND is_active', [body.memberId, who.pid]);
  if (!m) throw bad('invalid_member');
  const ids = Array.isArray(body.deliveryIds) ? body.deliveryIds : [];
  await db.query(`UPDATE deliveries SET member_id = $2, route_id = $3 WHERE partner_id = $1 AND id::text = ANY($4) AND status = 'scheduled'`, [who.pid, m.id, m.route_id, ids]);
  return partnerState(who);
});

// ---------------------------------------------------------------- start
server.listen(PORT, () => console.log(`JalLink API listening on :${PORT}`));
process.on('SIGTERM', () => { server.close(); db.end(); process.exit(0); });
