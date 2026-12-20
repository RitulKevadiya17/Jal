'use strict';
// JalLink API — Node 20+ built-ins only (no npm install needed).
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
    if (who && r.auth) {
      const u = await db.one('SELECT status FROM users WHERE id = $1', [who.uid]);
      if (!u || u.status === 'deleted') throw new HttpError(401, 'unauthorized', 'This account was deleted');
    }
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
  if (out && out.__html) { res.writeHead(status, { 'Content-Type': 'text/html; charset=utf-8' }); res.end(out.__html); }
  else { res.writeHead(status, { 'Content-Type': 'application/json; charset=utf-8' }); res.end(JSON.stringify(out ?? {})); }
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
// Money is in paise everywhere on the server. Rules: "JalLink plans, discounts and referrals" doc.
const PLAN_KINDS = ['daily', 'alternate', 'pack', 'monthly_bill'];
const num = async (key, fallback) => Number(await setting(key, fallback));
const rupeeRound = (paise) => Math.floor(paise / 100) * 100;           // discounts in whole rupees
const fmtDate = (d) => new Date(d).toLocaleDateString('en-GB', { day: '2-digit', month: 'short', year: 'numeric', timeZone: 'Asia/Kolkata' });
const istHour = () => new Date(Date.now() + 5.5 * 3600e3).getUTCHours();

async function tierFor(a) {
  if (!a) return 'standard';
  const from = await num('premium_from_floor', 2);
  const liftNormal = (await setting('lift_means_normal_price', true)) !== false;
  if (a.floor >= from && !(liftNormal && a.has_lift)) return 'premium';
  return 'standard';
}
const defaultAddress = (t, uid) => t.one('SELECT * FROM addresses WHERE user_id = $1 AND is_default AND deleted_at IS NULL ORDER BY created_at DESC LIMIT 1', [uid]);

// Zones (circles) of active suppliers that cover a point; one row per supplier, its smallest zone first.
async function zonesForPoint(t, lat, lng, partnerId = null) {
  return t.many(`SELECT DISTINCT ON (p.id) p.*, a.id AS area_id, a.name AS area_name, a.city AS area_city, a.price_normal, a.price_premium,
      a.radius_m, round(distance_m(a.center_lat, a.center_lng, $1, $2))::int AS dist_m,
      (p.accepting_new AND (a.max_customers IS NULL OR
        (SELECT count(*) FROM partner_connections c WHERE c.area_id = a.id AND c.status IN ('requested','accepted')) < a.max_customers)) AS has_capacity
    FROM partner_service_areas a JOIN partners p ON p.id = a.partner_id
    WHERE a.status = 'approved' AND a.kind = 'circle' AND p.status = 'active'
      AND distance_m(a.center_lat, a.center_lng, $1, $2) <= a.radius_m AND ($3::uuid IS NULL OR p.id = $3)
    ORDER BY p.id, a.radius_m, a.created_at`, [lat, lng, partnerId]);
}

async function offersFor(t, partnerId) {
  return t.many('SELECT id, title, kind, value, min_jars, first_plan_only FROM partner_offers WHERE partner_id = $1 AND is_active ORDER BY created_at', [partnerId]);
}
const offerDto = (o) => ({ id: o.id, title: o.title, kind: o.kind, value: o.kind === 'percent' ? o.value : o.value / 100, minJars: o.min_jars, firstPlanOnly: o.first_plan_only });

async function partnerDto(t, p, tier) {
  const slots = await t.many('SELECT id, starts::text, ends::text FROM delivery_slots WHERE partner_id = $1 AND is_active ORDER BY starts', [p.id]);
  const owner = await t.one('SELECT phone FROM users WHERE id = $1', [p.owner_user_id]);
  const offers = await offersFor(t, p.id);
  const price = p.price_normal != null ? Number(tier === 'premium' ? p.price_premium : p.price_normal) : null;
  return {
    id: p.id, name: p.business_name, initials: initials(p.business_name), rating: Number(p.rating_avg), ratingCount: p.rating_count,
    ratingText: p.rating_count > 0 ? null : 'New', zone: p.area_name || null, km: p.dist_m != null ? Math.round(p.dist_m / 100) / 10 : null,
    priceNormal: p.price_normal != null ? Number(p.price_normal) : null, pricePremium: p.price_premium != null ? Number(p.price_premium) : null,
    price, tier, deposit: Number(p.jar_deposit || 0),
    offers: offers.map(offerDto),
    slots: slots.map((s) => ({ id: s.id, label: slotLabel(s.starts, s.ends) })),
    since: String(new Date(p.created_at).getUTCFullYear()),
    phone: owner ? owner.phone.replace('+91', '').replace(/(\d{5})(\d{5})/, '$1 $2') : '',
    acceptingNew: p.accepting_new && p.has_capacity !== false, waterSource: p.water_source, bisLicence: p.bis_licence_no, labTest: p.last_lab_test,
  };
}

// ---------------------------------------------------------------- checkout
// Plan price - supplier offer + JalLink fee - ONE JalLink discount (coupon | welcome | credit) + jar deposit.
async function quoteV2(t, uid, body, { forRenewal = false } = {}) {
  const a = await defaultAddress(t, uid);
  if (!a) throw bad('address_required', 'Set your address first');
  if (a.lat == null || a.lng == null) throw bad('pin_required', 'Set your home on the map first');
  const p = await t.one('SELECT * FROM partners WHERE id = $1', [body.partnerId]);
  if (!p || p.status !== 'active') throw bad('partner_unavailable', 'This supplier is not available');
  const z = (await zonesForPoint(t, a.lat, a.lng, p.id))[0];
  if (!z) throw bad('not_served', 'This supplier does not deliver to your address');
  const tier = await tierFor(a);
  const ppj = Number(tier === 'premium' ? z.price_premium : z.price_normal);
  const kind = PLAN_KINDS.includes(body.kind) ? body.kind : 'daily';
  const jpd = Math.min(5, Math.max(1, Number(body.jarsPerDelivery) || 1));
  let jars;
  if (kind === 'daily') jars = 30 * jpd;
  else if (kind === 'alternate') jars = 15 * jpd;
  else if (kind === 'pack') {
    const sizes = await setting('pack_sizes', [10, 20, 50]);
    jars = Number(body.packSize);
    if (!sizes.includes(jars)) throw bad('pack_size', `Choose a pack of ${sizes.join(', ')} jars`);
  } else jars = 0;
  const subtotal = jars * ppj;

  // supplier offer (the supplier pays for it)
  const paidWithPartner = await t.one(`SELECT 1 FROM orders WHERE user_id = $1 AND partner_id = $2 AND status IN ('paid','created') LIMIT 1`, [uid, p.id]);
  let offer = null, offerAmt = 0;
  if (jars > 0) {
    for (const o of await offersFor(t, p.id)) {
      if (o.min_jars > jars || (o.first_plan_only && paidWithPartner)) continue;
      const amt = Math.min(subtotal, o.kind === 'percent' ? rupeeRound((subtotal * o.value) / 100) : o.value * jars);
      if (amt > offerAmt) { offerAmt = amt; offer = o; }
    }
  }
  const fee = kind === 'monthly_bill' ? 0 : await num('platform_fee_paise', 1000);

  // one JalLink discount, the biggest that applies (JalLink pays for it)
  const cap = Math.min(rupeeRound((subtotal * (await num('max_jallink_discount_pct', 50))) / 100), subtotal - offerAmt);
  const everPaid = await t.one(`SELECT 1 FROM orders WHERE user_id = $1 AND status IN ('paid','created') LIMIT 1`, [uid]);
  const cands = [];
  if (body.coupon && !forRenewal) {
    const r = await t.one(`SELECT * FROM discount_rules WHERE code = $1 AND is_active AND starts_at <= now() AND (ends_at IS NULL OR ends_at > now())`, [String(body.coupon).trim()]);
    if (!r) throw bad('coupon', 'This coupon code is not valid');
    if (r.first_order_only && everPaid) throw bad('coupon', 'This coupon is only for your first plan');
    if (subtotal < Number(r.min_order)) throw bad('coupon', `This coupon needs a plan of at least ₹${Number(r.min_order) / 100}`);
    const used = await t.one(`SELECT count(*)::int AS n FROM orders WHERE user_id = $1 AND promo_rule_id = $2 AND status IN ('paid','created')`, [uid, r.id]);
    if (used.n >= r.per_user_limit) throw bad('coupon', 'You have already used this coupon');
    if (r.usage_limit) { const all = await t.one(`SELECT count(*)::int AS n FROM orders WHERE promo_rule_id = $1 AND status IN ('paid','created')`, [r.id]); if (all.n >= r.usage_limit) throw bad('coupon', 'This coupon has run out'); }
    const amt = r.kind === 'percent' ? Math.min(Number(r.max_discount || Infinity), rupeeRound((subtotal * r.value) / 100)) : Number(r.value);
    cands.push({ kind: 'coupon', amount: amt, ruleId: r.id, label: `Coupon ${r.code}` });
  }
  if (!everPaid && !forRenewal) {
    const ref = await t.one(`SELECT r.id, u.full_name FROM referrals r JOIN users u ON u.id = r.referrer_user_id WHERE r.friend_user_id = $1 AND r.status = 'joined'`, [uid]);
    if (ref) cands.push({ kind: 'welcome', amount: await num('referral_friend_discount_paise', 5000), referralId: ref.id, label: `Welcome offer (invited by ${ref.full_name || 'a friend'})` });
  }
  if (body.useCredit !== false) {
    const bal = await t.one('SELECT available FROM v_credit_balance WHERE user_id = $1', [uid]);
    const avail = Number(bal ? bal.available : 0);
    if (avail > 0) cands.push({ kind: 'credit', amount: avail, label: 'JalLink credit' });
  }
  let disc = null;
  if (jars > 0) for (const c of cands) { const amt = Math.max(0, Math.min(c.amount, cap)); if (amt > 0 && (!disc || amt > disc.amount)) disc = { ...c, amount: amt }; }
  const discAmt = disc ? disc.amount : 0;

  // refundable jar deposit, only for jars not already covered
  const h = await t.one('SELECT * FROM jar_holdings WHERE user_id = $1 AND partner_id = $2', [uid, p.id]);
  const rate = h && h.jars > 0 ? Number(h.deposit_rate) : Number(p.jar_deposit);
  const atHome = kind === 'pack' ? 1 : jpd;
  const deposit = Math.max(0, atHome * rate - Number(h ? h.deposit_paid : 0));

  const total = subtotal - offerAmt - discAmt + fee + deposit;
  const lines = [];
  if (jars) lines.push({ label: `${jars} jars × ₹${ppj / 100}${tier === 'premium' ? ' (upper floor)' : ''}`, amount: subtotal });
  if (offerAmt) lines.push({ label: `${offer.title} (from ${p.business_name})`, amount: -offerAmt });
  if (fee) lines.push({ label: 'JalLink fee', amount: fee });
  if (discAmt) lines.push({ label: disc.label, amount: -discAmt });
  if (deposit) lines.push({ label: `Jar deposit, refundable (${atHome} jar${atHome > 1 ? 's' : ''})`, amount: deposit });
  return {
    partnerId: p.id, partnerName: p.business_name, areaId: z.area_id, zone: z.area_name, tier, kind, jarsPerDelivery: jpd, jars,
    pricePerJar: ppj, subtotal, supplierOffer: offerAmt, supplierOfferId: offer && offer.id, platformFee: fee,
    jallinkDiscount: discAmt, discountKind: disc && disc.kind, couponRuleId: disc && disc.ruleId, referralId: disc && disc.referralId,
    deposit, total, lines, validityDays: kind === 'monthly_bill' ? null : await num('plan_validity_days', 60),
    commissionPct: await num('commission_pct', 3),
  };
}

// Creates the order, payment and plan. Used by checkout and by AutoPay renewals (frozen quote, credit already reserved).
async function placeOrder(t, uid, q, opts = {}) {
  const a = await defaultAddress(t, uid);
  const live = await t.one(`SELECT * FROM subscriptions WHERE user_id = $1 AND address_id = $2 AND status IN ('active','paused') ORDER BY created_at DESC LIMIT 1`, [uid, a.id]);
  const open = await t.one(`SELECT id FROM partner_connections WHERE user_id = $1 AND address_id = $2 AND status = 'requested'`, [uid, a.id]);
  if (open && !opts.autopay) throw bad('request_open', 'You already have a request waiting for a supplier');
  if (live && live.partner_id !== q.partnerId) throw bad('other_supplier', 'You already have a plan with another supplier. Cancel it first to switch.');
  const p = await t.one('SELECT * FROM partners WHERE id = $1', [q.partnerId]);
  const sameSupplier = !!live || !!opts.autopay;
  if (!sameSupplier && !p.accepting_new) throw bad('partner_full', 'This supplier is not taking new customers right now');
  if (q.kind === 'monthly_bill' && !opts.autopay && !opts.mandate) throw bad('autopay_required', 'The monthly bill needs AutoPay switched on');

  const usesPromo = q.discountKind === 'coupon' || q.discountKind === 'welcome';
  const creditUsed = q.discountKind === 'credit' ? q.jallinkDiscount : 0;
  const orderNo = 'JL-' + (30000 + Math.floor(Math.random() * 900000));
  const paidNow = sameSupplier;
  const order = await t.one(`INSERT INTO orders(order_no, user_id, partner_id, address_id, type, plan_kind, area_id, tier, jar_count, price_per_jar,
      subtotal, supplier_offer, supplier_offer_id, platform_fee, deposit, promo_rule_id, promo_discount, credit_used, jallink_discount_kind,
      commission_pct, total, status, idempotency_key, paid_at, via_autopay)
    VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14,$15,$16,$17,$18,$19,$20,$21,$22,$23,$24,$25) RETURNING id`,
  [orderNo, uid, q.partnerId, a.id, live ? 'recharge' : 'plan', q.kind, q.areaId, q.tier, q.jars || q.jarsPerDelivery, q.pricePerJar,
    q.subtotal, q.supplierOffer, q.supplierOfferId, q.platformFee, q.deposit, q.discountKind === 'coupon' ? q.couponRuleId : null,
    usesPromo ? q.jallinkDiscount : 0, creditUsed, q.discountKind, q.commissionPct, q.total,
    paidNow ? 'paid' : 'created', opts.idempotencyKey || crypto.randomUUID(), paidNow ? new Date() : null, !!opts.autopay]);
  await t.query(`INSERT INTO payments(order_id, provider_order_id, provider_payment_id, method, amount, status, signature_verified)
                 VALUES ($1, $2, $3, $4, $5, $6, true)`,
  [order.id, 'order_demo_' + order.id.slice(0, 8), 'pay_demo_' + order.id.slice(0, 8), opts.autopay ? 'upi_autopay' : (opts.method || 'upi'), q.total, paidNow ? 'captured' : 'authorized']);
  if (creditUsed > 0) {
    if (opts.reservedCreditId) await t.query('UPDATE credit_ledger SET order_id = $2, note = $3 WHERE id = $1', [opts.reservedCreditId, order.id, `Used on ${q.jars}-jar plan (AutoPay)`]);
    else await t.query(`INSERT INTO credit_ledger(user_id, entry_type, state, amount, order_id, note) VALUES ($1, 'used', 'available', $2, $3, $4)`,
      [uid, -creditUsed, order.id, `Used on ${q.jars}-jar plan`]);
  }
  if (q.discountKind === 'welcome') await t.query('UPDATE referrals SET friend_order_id = $2 WHERE id = $1', [q.referralId, order.id]);

  const jarsTotal = q.kind === 'monthly_bill' ? 1000 : q.jars;
  const net = q.kind === 'monthly_bill' ? q.pricePerJar : (q.subtotal - q.supplierOffer) / q.jars;
  const supplierNet = Math.round(net * (100 - q.commissionPct)) / 100;
  const validity = q.kind === 'monthly_bill' ? 3650 : q.validityDays;
  const status = sameSupplier ? 'queued' : 'pending_payment';
  const sub = await t.one(`INSERT INTO subscriptions(user_id, partner_id, address_id, order_id, tier, jars_total, price_paid, starts_on, ends_on, status,
      plan_kind, jars_per_delivery, area_id, price_per_jar, cash_for_jars, credit_for_jars, supplier_net_per_jar, auto_renew)
    VALUES ($1,$2,$3,$4,$5,$6,$7,$8::date,$8::date + $9::int,$10,$11,$12,$13,$14,$15,$16,$17,$18) RETURNING id`,
  [uid, q.partnerId, a.id, order.id, q.tier, jarsTotal, q.total, istToday(), validity, status, q.kind, q.jarsPerDelivery, q.areaId, q.pricePerJar,
    q.subtotal - q.supplierOffer - (usesPromo ? q.jallinkDiscount : 0) - creditUsed, creditUsed, supplierNet,
    !!(opts.autopay || opts.mandate) && q.kind !== 'monthly_bill']);
  if (opts.mandate) await ensureMandate(t, uid, q.partnerId, opts.mandateMax);

  if (!live && opts.autopay && opts.prevSub) await activateQueued(t, opts.prevSub);
  if (!sameSupplier) {
    if (q.kind !== 'pack') {
      const slots = await t.many('SELECT id FROM delivery_slots WHERE partner_id = $1 AND is_active ORDER BY starts', [q.partnerId]);
      const slot = slots.find((s) => s.id === opts.slotId) || slots[0];
      if (slot) await t.query(`INSERT INTO schedules(subscription_id, frequency, jars_per_delivery, slot_id, effective_from) VALUES ($1, $2, $3, $4, $5::date + 1)`,
        [sub.id, q.kind === 'alternate' || opts.frequency === 'alternate' ? 'alternate' : 'daily', q.jarsPerDelivery, slot.id, istToday()]);
    }
    const win = await num('partner_accept_window_min', 120);
    await t.query(`INSERT INTO partner_connections(user_id, address_id, partner_id, area_id, order_id, respond_by)
                   VALUES ($1, $2, $3, $4, $5, now() + ($6 || ' minutes')::interval)`, [uid, a.id, q.partnerId, q.areaId, order.id, String(win)]);
    await notify(t, p.owner_user_id, 'partner', 'New customer request',
      `A new customer in ${q.zone} wants ${q.kind === 'pack' ? `a ${q.jars}-jar pack` : q.kind === 'monthly_bill' ? 'a monthly bill plan' : `${q.jars} jars`}. Answer within ${win / 60} hours.`);
  }
  return { orderId: order.id, subscriptionId: sub.id, queued: sameSupplier };
}

const notify = (t, userId, category, title, body) =>
  t.query('INSERT INTO notifications(user_id, category, title, body) VALUES ($1, $2, $3, $4)', [userId, category, title, body]);

async function ensureMandate(t, uid, partnerId, max) {
  const m = await t.one(`SELECT * FROM autopay_mandates WHERE user_id = $1 AND partner_id = $2 AND status = 'active'`, [uid, partnerId]);
  if (m) { if (max) await t.query('UPDATE autopay_mandates SET max_amount = $2 WHERE id = $1', [m.id, max]); return m; }
  return t.one(`INSERT INTO autopay_mandates(user_id, partner_id, max_amount) VALUES ($1, $2, $3) RETURNING *`,
    [uid, partnerId, max || (await num('autopay_default_max_paise', 200000))]);
}

// A plan finished: start the queued (already paid) renewal from tomorrow.
async function activateQueued(t, sub) {
  const nx = await t.one(`SELECT * FROM subscriptions WHERE user_id = $1 AND address_id = $2 AND status = 'queued' ORDER BY created_at LIMIT 1`, [sub.user_id, sub.address_id]);
  if (!nx) return null;
  const from = addDays(istToday(), 1);
  const validity = nx.plan_kind === 'monthly_bill' ? 3650 : await num('plan_validity_days', 60);
  await t.query(`UPDATE subscriptions SET status = 'active', starts_on = $2, ends_on = $2::date + $3::int WHERE id = $1`, [nx.id, from, validity]);
  await t.query(`UPDATE orders SET status = 'paid', paid_at = COALESCE(paid_at, now()) WHERE id = $1`, [nx.order_id]);
  if (nx.plan_kind !== 'pack') {
    await t.query(`INSERT INTO schedules(subscription_id, frequency, weekdays, jars_per_delivery, slot_id, route_id, effective_from)
      SELECT $1, frequency, weekdays, $3, slot_id, route_id, $4::date FROM schedules WHERE subscription_id = $2 ORDER BY created_at DESC LIMIT 1`,
    [nx.id, sub.id, nx.jars_per_delivery, from]);
  }
  return nx;
}

// ---------------------------------------------------------------- AutoPay (simulated gateway)
// Renew when few jars are left: the amount is fixed (credit applied) BEFORE the 24-hour notice.
async function scheduleRenewal(t, subId) {
  const s = await t.one('SELECT * FROM subscriptions WHERE id = $1', [subId]);
  if (!s || s.status !== 'active' || !s.auto_renew || !['daily', 'alternate', 'pack'].includes(s.plan_kind)) return;
  if (s.jars_total - s.jars_used > (await num('renew_at_jars_left', 3))) return;
  const queued = await t.one(`SELECT 1 FROM subscriptions WHERE user_id = $1 AND address_id = $2 AND status = 'queued'`, [s.user_id, s.address_id]);
  const openCharge = await t.one(`SELECT 1 FROM autopay_charges WHERE subscription_id = $1 AND kind = 'renewal' AND status IN ('scheduled','needs_approval','charged')`, [s.id]);
  if (queued || openCharge) return;
  const m = await t.one(`SELECT * FROM autopay_mandates WHERE user_id = $1 AND partner_id = $2 AND status = 'active'`, [s.user_id, s.partner_id]);
  if (!m) return;
  let q;
  try { q = await quoteV2(t, s.user_id, { partnerId: s.partner_id, kind: s.plan_kind, jarsPerDelivery: s.jars_per_delivery, packSize: s.jars_total }, { forRenewal: true }); } catch (e) { return; }
  const hours = await num('autopay_notice_hours', 24);
  const p = await t.one('SELECT business_name FROM partners WHERE id = $1', [s.partner_id]);
  if (q.total > Number(m.max_amount)) {
    await t.query(`INSERT INTO autopay_charges(mandate_id, user_id, partner_id, subscription_id, kind, amount, breakdown, notify_at, charge_at, status)
                   VALUES ($1,$2,$3,$4,'renewal',$5,$6, now(), now(), 'needs_approval')`, [m.id, s.user_id, s.partner_id, s.id, q.total, q]);
    await notify(t, s.user_id, 'payment', 'Approve your next plan', `Your next plan costs ₹${q.total / 100}, above your AutoPay limit of ₹${Number(m.max_amount) / 100}. Open JalLink to pay.`);
    return;
  }
  if (q.discountKind === 'credit') {
    const r = await t.one(`INSERT INTO credit_ledger(user_id, entry_type, state, amount, note) VALUES ($1, 'used', 'available', $2, 'Reserved for AutoPay renewal') RETURNING id`, [s.user_id, -q.jallinkDiscount]);
    q.reservedCreditId = r.id;
  }
  const c = await t.one(`INSERT INTO autopay_charges(mandate_id, user_id, partner_id, subscription_id, kind, amount, breakdown, notify_at, charge_at)
                 VALUES ($1,$2,$3,$4,'renewal',$5,$6, now(), now() + ($7 || ' hours')::interval) RETURNING charge_at`, [m.id, s.user_id, s.partner_id, s.id, q.total, q, String(hours)]);
  await notify(t, s.user_id, 'payment', `₹${q.total / 100} will be charged by AutoPay`,
    `JalLink – ${p.business_name}: ${q.jars} more jars, charged on ${fmtDate(c.charge_at)}. ${q.lines.map((l) => `${l.label} ${l.amount < 0 ? '−' : ''}₹${Math.abs(l.amount) / 100}`).join(' · ')}`);
}

// Close a monthly bill: jars delivered in the month x locked price + fee - credit (capped).
async function closeBill(t, s, monthStart) {
  const exists = await t.one('SELECT 1 FROM monthly_bills WHERE subscription_id = $1 AND month = $2', [s.id, monthStart]);
  if (exists) return;
  const d = await t.one(`SELECT COALESCE(sum(jars), 0)::int AS jars FROM deliveries WHERE subscription_id = $1 AND status IN ('delivered','completed','issue')
                         AND date_trunc('month', delivery_date) = $2::date`, [s.id, monthStart]);
  if (!d.jars) return;
  const jarsAmt = d.jars * Number(s.price_per_jar);
  const fee = await num('platform_fee_paise', 1000);
  const bal = await t.one('SELECT available FROM v_credit_balance WHERE user_id = $1', [s.user_id]);
  const credit = Math.max(0, Math.min(Number(bal ? bal.available : 0), rupeeRound((jarsAmt * (await num('max_jallink_discount_pct', 50))) / 100)));
  const amount = jarsAmt + fee - credit;
  const breakdown = { jars: d.jars, pricePerJar: Number(s.price_per_jar), jarsAmount: jarsAmt, platformFee: fee, creditUsed: credit, total: amount,
    lines: [{ label: `${d.jars} jars × ₹${Number(s.price_per_jar) / 100}`, amount: jarsAmt }, { label: 'JalLink fee', amount: fee }, ...(credit ? [{ label: 'JalLink credit', amount: -credit }] : [])] };
  const b = await t.one(`INSERT INTO monthly_bills(subscription_id, user_id, partner_id, month, jars, amount, breakdown) VALUES ($1,$2,$3,$4,$5,$6,$7) RETURNING id`,
    [s.id, s.user_id, s.partner_id, monthStart, d.jars, amount, breakdown]);
  if (credit) {
    const r = await t.one(`INSERT INTO credit_ledger(user_id, entry_type, state, amount, note) VALUES ($1, 'used', 'available', $2, 'Used on monthly bill') RETURNING id`, [s.user_id, -credit]);
    breakdown.reservedCreditId = r.id;
  }
  const m = await t.one(`SELECT * FROM autopay_mandates WHERE user_id = $1 AND partner_id = $2 AND status = 'active'`, [s.user_id, s.partner_id]);
  const hours = await num('autopay_notice_hours', 24);
  await t.query(`INSERT INTO autopay_charges(mandate_id, user_id, partner_id, subscription_id, bill_id, kind, amount, breakdown, notify_at, charge_at)
                 VALUES ($1,$2,$3,$4,$5,'bill',$6,$7, now(), now() + ($8 || ' hours')::interval)`, [m && m.id, s.user_id, s.partner_id, s.id, b.id, amount, breakdown, String(hours)]);
  await notify(t, s.user_id, 'payment', `Monthly bill ₹${amount / 100}`, `${d.jars} jars in ${new Date(monthStart).toLocaleDateString('en-GB', { month: 'long', year: 'numeric' })}. AutoPay charges it in ${hours} hours.`);
}

// Runs due work: monthly bills for finished months, and charges whose notice time has passed.
// `now` can be moved forward only by the demo /dev/tick route.
async function runAutopay(nowMs = Date.now(), { closeCurrentMonth = false } = {}) {
  const now = new Date(nowMs);
  await db.tx(async (t) => {
    const thisMonth = new Date(Date.UTC(now.getUTCFullYear(), now.getUTCMonth(), 1)).toISOString().slice(0, 10);
    const subs = await t.many(`SELECT * FROM subscriptions WHERE plan_kind = 'monthly_bill' AND status IN ('active','paused','cancelled')`);
    for (const s of subs) {
      const months = await t.many(`SELECT DISTINCT date_trunc('month', delivery_date)::date::text AS m FROM deliveries WHERE subscription_id = $1
        AND status IN ('delivered','completed','issue') AND (date_trunc('month', delivery_date)::date < $2::date OR $3)`, [s.id, thisMonth, closeCurrentMonth]);
      for (const x of months) await closeBill(t, s, x.m);
    }
    const due = await t.many(`SELECT * FROM autopay_charges WHERE status = 'scheduled' AND charge_at <= $1 ORDER BY charge_at FOR UPDATE SKIP LOCKED`, [now]);
    for (const c of due) {
      const m = c.mandate_id && await t.one(`SELECT * FROM autopay_mandates WHERE id = $1 AND status = 'active'`, [c.mandate_id]);
      const b = c.breakdown;
      if (!m) {
        await t.query(`UPDATE autopay_charges SET status = 'failed', failure_reason = 'AutoPay is off' WHERE id = $1`, [c.id]);
        if (b.reservedCreditId) await t.query(`UPDATE credit_ledger SET state = 'void' WHERE id = $1`, [b.reservedCreditId]);
        if (c.kind === 'bill') {
          await t.query(`UPDATE monthly_bills SET status = 'failed' WHERE id = $1`, [c.bill_id]);
          await t.query(`UPDATE subscriptions SET payment_due_since = COALESCE(payment_due_since, $2::date) WHERE id = $1`, [c.subscription_id, istToday()]);
          await notify(t, c.user_id, 'payment', 'Monthly bill not paid', `Pay ₹${c.amount / 100} in the app. Deliveries pause after ${await num('bill_grace_days', 3)} days.`);
        } else await notify(t, c.user_id, 'payment', 'AutoPay could not renew your plan', 'Buy your next plan in the app to keep deliveries going.');
        continue;
      }
      if (c.kind === 'renewal') {
        const prev = await t.one('SELECT * FROM subscriptions WHERE id = $1', [c.subscription_id]);
        const r = await placeOrder(t, c.user_id, b, { autopay: true, reservedCreditId: b.reservedCreditId, prevSub: prev });
        await t.query(`UPDATE autopay_charges SET status = 'charged', order_id = $2 WHERE id = $1`, [c.id, r.orderId]);
        await notify(t, c.user_id, 'payment', `AutoPay paid ₹${c.amount / 100}`, `Your next ${b.jars} jars start when the current plan ends.`);
      } else {
        const s = await t.one('SELECT * FROM subscriptions WHERE id = $1', [c.subscription_id]);
        const o = await t.one(`INSERT INTO orders(order_no, user_id, partner_id, address_id, type, plan_kind, area_id, tier, jar_count, price_per_jar, subtotal,
            platform_fee, credit_used, jallink_discount_kind, commission_pct, total, status, idempotency_key, paid_at, via_autopay)
          VALUES ($1,$2,$3,$4,'recharge','monthly_bill',$5,$6,$7,$8,$9,$10,$11,$12,$13,$14,'paid',$15, now(), true) RETURNING id`,
        ['JL-' + (30000 + Math.floor(Math.random() * 900000)), c.user_id, c.partner_id, s.address_id, s.area_id, s.tier, b.jars, b.pricePerJar, b.jarsAmount,
          b.platformFee, b.creditUsed, b.creditUsed ? 'credit' : null, await num('commission_pct', 3), c.amount, crypto.randomUUID()]);
        await t.query(`INSERT INTO payments(order_id, provider_order_id, provider_payment_id, method, amount, status, signature_verified) VALUES ($1,$2,$3,'upi_autopay',$4,'captured',true)`,
          [o.id, 'order_demo_' + o.id.slice(0, 8), 'pay_demo_' + o.id.slice(0, 8), c.amount]);
        if (b.reservedCreditId) await t.query('UPDATE credit_ledger SET order_id = $2 WHERE id = $1', [b.reservedCreditId, o.id]);
        await t.query(`UPDATE monthly_bills SET status = 'paid', order_id = $2 WHERE id = $1`, [c.bill_id, o.id]);
        await t.query(`UPDATE subscriptions SET payment_due_since = NULL WHERE id = $1`, [c.subscription_id]);
        await t.query(`UPDATE autopay_charges SET status = 'charged', order_id = $2 WHERE id = $1`, [c.id, o.id]);
        await notify(t, c.user_id, 'payment', `AutoPay paid your bill: ₹${c.amount / 100}`, `${b.jars} jars.`);
      }
    }
  });
}
const autopaySafe = () => runAutopay().catch((e) => console.error('autopay', e.message));

// ---------------------------------------------------------------- refunds
// Cancel a plan: unused share of the cash paid comes back as money, unused share of credit as credit.
async function cancelPlan(t, s, reason) {
  const o = await t.one('SELECT * FROM orders WHERE id = $1', [s.order_id]);
  const pay = await t.one('SELECT id FROM payments WHERE order_id = $1 ORDER BY created_at LIMIT 1', [s.order_id]);
  let cash = 0, credit = 0;
  if (s.plan_kind !== 'monthly_bill') {
    const unused = s.jars_total - s.jars_used;
    cash = Math.round((unused * Number(s.cash_for_jars)) / s.jars_total);
    credit = Math.round((unused * Number(s.credit_for_jars)) / s.jars_total);
    if (s.jars_used === 0) cash += Number(o.platform_fee);
  }
  await t.query(`UPDATE subscriptions SET status = 'cancelled', cancelled_at = now(), cancel_reason = $2, auto_renew = false,
                 refunded_cash = $3, refunded_credit = $4 WHERE id = $1`, [s.id, reason || null, cash, credit]);
  await t.query(`DELETE FROM deliveries WHERE subscription_id = $1 AND status = 'scheduled' AND delivery_date > $2::date`, [s.id, istToday()]);
  const open = await t.many(`UPDATE autopay_charges SET status = 'cancelled' WHERE subscription_id = $1 AND status IN ('scheduled','needs_approval') RETURNING breakdown`, [s.id]);
  for (const c of open) if (c.breakdown.reservedCreditId) await t.query(`UPDATE credit_ledger SET state = 'void' WHERE id = $1`, [c.breakdown.reservedCreditId]);
  if (cash > 0 && pay) await t.query(`INSERT INTO refunds(payment_id, amount, reason, status, created_by_actor) VALUES ($1, $2, $3, 'processed', 'system')`, [pay.id, cash, `Cancelled plan: ${s.jars_total - s.jars_used} unused jars`]);
  if (cash > 0) await t.query(`UPDATE orders SET status = 'partially_refunded' WHERE id = $1 AND status = 'paid'`, [s.order_id]);
  if (credit > 0) {
    const days = await num('credit_expiry_days', 180);
    await t.query(`INSERT INTO credit_ledger(user_id, entry_type, state, amount, order_id, expires_at, note) VALUES ($1, 'earned', 'available', $2, $3, now() + ($4 || ' days')::interval, 'Credit returned · cancelled plan')`,
      [s.user_id, credit, s.order_id, String(days)]);
  }
  return { cash, credit };
}

// ---------------------------------------------------------------- state
async function customerState(uid) {
  const user = await db.one('SELECT id, phone, full_name, email FROM users WHERE id = $1', [uid]);
  const a = await defaultAddress(db, uid);
  const tier = await tierFor(a);
  const address = a && { id: a.id, label: a.label, line1: a.line1, society: a.society, area: a.line2, city: a.city, pincode: a.pincode, landmark: a.landmark,
    floor: a.floor, hasLift: a.has_lift, leaveAtDoor: a.leave_at_door, lat: a.lat, lng: a.lng,
    text: [a.line1, a.society, a.line2, [a.city, a.pincode].filter(Boolean).join(' ')].filter(Boolean).join(', ') };

  const s = await db.one(`SELECT * FROM subscriptions WHERE user_id = $1 AND status IN ('active','paused','pending_payment') ORDER BY created_at DESC LIMIT 1`, [uid]);
  const queued = s ? await db.one(`SELECT * FROM subscriptions WHERE user_id = $1 AND address_id = $2 AND status = 'queued' ORDER BY created_at LIMIT 1`, [uid, s.address_id]) : null;
  const conn = await db.one(`SELECT c.*, o.total, u.full_name AS rider_name FROM partner_connections c
    LEFT JOIN orders o ON o.id = c.order_id LEFT JOIN partner_members m ON m.id = c.rider_member_id LEFT JOIN users u ON u.id = m.user_id
    WHERE c.user_id = $1 ORDER BY c.requested_at DESC LIMIT 1`, [uid]);
  const partnerId = (s && s.partner_id) || (conn && ['requested', 'accepted'].includes(conn.status) && conn.partner_id) || null;
  let p = null;
  if (partnerId) {
    p = (a && a.lat != null && (await zonesForPoint(db, a.lat, a.lng, partnerId))[0]) || await db.one('SELECT * FROM partners WHERE id = $1', [partnerId]);
  }

  let schedule = null, skipped = [], upcoming = [], next = null;
  if (s && s.plan_kind !== 'pack') {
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
      next = upcoming.find((d) => !skipped.includes(d) && (d > today || istHour() < 11)) || null;
    }
  }
  const pauses = s ? await db.many(`SELECT from_date::text, to_date::text FROM subscription_pauses WHERE subscription_id = $1 AND cancelled_at IS NULL AND to_date >= current_date`, [s.id]) : [];
  const charge = s ? await db.one(`SELECT amount, breakdown, charge_at, status, kind FROM autopay_charges WHERE user_id = $1 AND status IN ('scheduled','needs_approval') ORDER BY created_at DESC LIMIT 1`, [uid]) : null;
  const mandate = partnerId ? await db.one(`SELECT max_amount FROM autopay_mandates WHERE user_id = $1 AND partner_id = $2 AND status = 'active'`, [uid, partnerId]) : null;
  const bills = s && s.plan_kind === 'monthly_bill' ? await db.many(`SELECT month::text, jars, amount, status FROM monthly_bills WHERE subscription_id = $1 ORDER BY month DESC LIMIT 6`, [s.id]) : [];
  const runningJars = s && s.plan_kind === 'monthly_bill' ? (await db.one(`SELECT COALESCE(sum(jars),0)::int AS n FROM deliveries WHERE subscription_id = $1
      AND status IN ('delivered','completed','issue') AND date_trunc('month', delivery_date) = date_trunc('month', $2::date)`, [s.id, istToday()])).n : 0;
  const holding = partnerId ? await db.one('SELECT jars, deposit_paid FROM jar_holdings WHERE user_id = $1 AND partner_id = $2', [uid, partnerId]) : null;
  const order = s ? await db.one('SELECT * FROM orders WHERE id = $1', [s.order_id]) : null;

  // credit + referral
  const bal = await db.one('SELECT * FROM v_credit_balance WHERE user_id = $1', [uid]);
  const entries = await db.many(`SELECT note, entry_type, amount, created_at, expires_at FROM credit_ledger WHERE user_id = $1 AND state <> 'void' ORDER BY created_at DESC LIMIT 30`, [uid]);
  const ra = await db.one('SELECT code FROM referral_accounts WHERE user_id = $1', [uid]);
  const friends = await db.many(`SELECT r.status, r.block_reason, r.rewarded_at, r.created_at, u.full_name, u.phone FROM referrals r JOIN users u ON u.id = r.friend_user_id
    WHERE r.referrer_user_id = $1 ORDER BY r.created_at DESC`, [uid]);
  const mine = await db.one(`SELECT r.status, u.full_name FROM referrals r JOIN users u ON u.id = r.referrer_user_id WHERE r.friend_user_id = $1`, [uid]);
  const everPaid = await db.one(`SELECT 1 FROM orders WHERE user_id = $1 AND status IN ('paid','created') LIMIT 1`, [uid]);
  const reward = await num('referral_reward_paise', 10000), welcome = await num('referral_friend_discount_paise', 5000);
  const biz = await db.one(`SELECT b.*, c.name AS category FROM business_profiles b JOIN business_categories c ON c.id = b.category_id WHERE b.user_id = $1 LIMIT 1`, [uid]);
  const unread = await db.one('SELECT count(*)::int AS n FROM notifications WHERE user_id = $1 AND read_at IS NULL', [uid]);
  const mask = (ph) => ph.replace('+91', '').replace(/^(\d{2})\d{5}(\d{3})$/, '$1xxxxx$2');

  return {
    user: { id: user.id, name: user.full_name || '', phone: user.phone, email: user.email },
    needsPin: !a || a.lat == null, // old addresses (pincode only) must be placed on the map once
    address, tier, tierLabel: tier === 'premium' ? 'Upper floor price (no lift)' : 'Normal price',
    partner: p ? await partnerDto(db, p, tier) : null,
    subscription: s && {
      id: s.id, partnerId: s.partner_id, kind: s.plan_kind, tier: s.tier, status: s.status, paused: s.status === 'paused' || pauses.length > 0,
      pricePerJar: Number(s.price_per_jar), jarsPerDelivery: s.jars_per_delivery,
      jarsTotal: s.plan_kind === 'monthly_bill' ? null : s.jars_total, jarsUsed: s.jars_used, jarsLeft: s.plan_kind === 'monthly_bill' ? null : s.jars_total - s.jars_used,
      startsOn: s.starts_on, endsOn: s.plan_kind === 'monthly_bill' ? null : s.ends_on, pricePaid: Number(s.price_paid), autoRenew: s.auto_renew,
      paymentDue: !!s.payment_due_since, pausedDaysUsed: s.paused_days_used, monthJars: runningJars,
      bill: order && { subtotal: Number(order.subtotal), supplierOffer: Number(order.supplier_offer), platformFee: Number(order.platform_fee),
        discount: Number(order.promo_discount) + Number(order.credit_used), discountKind: order.jallink_discount_kind, deposit: Number(order.deposit), total: Number(order.total) },
    },
    nextPlan: queued && { kind: queued.plan_kind, jars: queued.jars_total, pricePaid: Number(queued.price_paid) },
    autopay: { on: !!mandate, max: mandate ? Number(mandate.max_amount) : await num('autopay_default_max_paise', 200000),
      nextCharge: charge && { amount: Number(charge.amount), at: charge.charge_at, kind: charge.kind, needsApproval: charge.status === 'needs_approval', lines: charge.breakdown.lines || [] } },
    bills: bills.map((b) => ({ month: b.month, jars: b.jars, amount: Number(b.amount), status: b.status })),
    jars: holding && { atHome: holding.jars, depositPaid: Number(holding.deposit_paid) },
    schedule, skipped, upcoming, nextDelivery: next, pauses,
    connection: conn && {
      id: conn.id, status: conn.status, partnerId: conn.partner_id, amountHeld: Number(conn.total || 0),
      requestedAt: conn.requested_at, respondBy: conn.respond_by, rider: conn.rider_name, firstDelivery: conn.first_delivery_on, declineReason: conn.decline_reason,
    },
    credit: {
      available: Number(bal ? bal.available : 0), received: Number(bal ? bal.earned_total : 0), used: Number(bal ? bal.used_total : 0),
      entries: entries.map((e) => ({ title: e.note || (e.entry_type === 'used' ? 'Used on plan' : 'Credit'), detail: fmtDate(e.created_at) + (e.expires_at && e.amount > 0 ? ` · expires ${fmtDate(e.expires_at)}` : ''), amount: Number(e.amount) })),
    },
    referral: {
      code: ra && ra.code, reward, friendDiscount: welcome, monthlyLimit: await num('referral_monthly_limit', 10),
      shareText: ra ? `Get ₹${welcome / 100} off your first water plan on JalLink. Use my code ${ra.code} when you sign up.` : '',
      friends: friends.map((f) => ({ name: f.full_name || mask(f.phone), status: f.status === 'rewarded' ? 'rewarded' : f.status === 'blocked' ? 'not_eligible' : 'waiting_first_delivery',
        reason: f.block_reason, date: fmtDate(f.rewarded_at || f.created_at) })),
      invitedBy: mine && { name: mine.full_name, welcomeAvailable: mine.status === 'joined' && !everPaid },
      canEnterCode: !mine && !everPaid,
    },
    business: biz && { id: biz.id, name: biz.name, category: biz.category, listed: biz.is_listed, description: biz.description, phone: biz.contact_phone },
    unread: unread.n,
  };
}

route('GET', '/me', 'customer', async ({ who }) => { await autopaySafe(); return customerState(who.uid); });

route('PUT', '/me/profile', 'customer', async ({ who, body }) => {
  await db.query('UPDATE users SET full_name = COALESCE($2, full_name), email = COALESCE($3, email) WHERE id = $1', [who.uid, body.name || null, body.email || null]);
  return customerState(who.uid);
});

// Address = a map pin (lat/lng from GPS or a dragged pin) + what GPS can't know.
// ---------------------------------------------------------------- addresses (several saved: Home, Work, Other…)
// The DEFAULT address is the one deliveries and supplier matching use. A running plan or a request
// waiting for a supplier keeps its address: you cannot switch away from it until that ends.
const addrText = (a) => [a.line1, a.society, a.line2, [a.city, a.pincode].filter(Boolean).join(' ')].filter(Boolean).join(', ');
const liveOnAddress = (t, uid, addressId) => t.one(`SELECT
    (SELECT count(*)::int FROM subscriptions WHERE user_id = $1 AND address_id = $2 AND status IN ('active','paused','pending_payment','queued')) AS plans,
    (SELECT count(*)::int FROM partner_connections WHERE user_id = $1 AND address_id = $2 AND status = 'requested') AS requests`, [uid, addressId]);
const cleanLabel = (v) => {
  const l = String(v || 'Home').trim().slice(0, 20);
  return l || 'Home';
};

route('POST', '/me/address', 'customer', async ({ who, body }) => {
  const line1 = String(body.line1 || '').trim();
  const society = String(body.society || '').trim();
  const area = String(body.area || body.line2 || '').trim();
  const city = String(body.city || '').trim();
  const pincode = String(body.pincode || '').replace(/\s/g, '');
  const lat = Number(body.lat), lng = Number(body.lng);
  if (body.lat == null || body.lng == null || !isFinite(lat) || !isFinite(lng) || Math.abs(lat) > 90 || Math.abs(lng) > 180) throw bad('pin_required', 'Put the pin on your building on the map');
  if (!line1) throw bad('line1_required', 'Enter your house or flat number');
  if (!area) throw bad('area_required', 'Enter your area or locality');
  if (!city) throw bad('city_required', 'Enter your city');
  if (pincode && !/^[1-9]\d{5}$/.test(pincode)) throw bad('pincode', 'Pincode must be 6 digits');
  const floor = Math.min(60, Math.max(0, Number(body.floor) || 0));
  const vals = [line1, society || null, area, city, pincode || null, String(body.landmark || '').trim() || null, floor, !!body.hasLift, !!body.leaveAtDoor,
    String(body.note || '').trim() || null, lat, lng, Number(body.accuracyM) || null, cleanLabel(body.label)];
  let notice = null;
  await db.tx(async (t) => {
    if (body.name) await t.query('UPDATE users SET full_name = $2 WHERE id = $1', [who.uid, String(body.name).trim()]);
    let id = body.id ? String(body.id) : null;
    if (!id && body.replace !== true) {
      // older app versions send no id: they mean "my (default) address"
      const cur = await defaultAddress(t, who.uid);
      if (cur && body.newAddress !== true) id = cur.id;
    }
    if (id) {
      const own = await t.one('SELECT id FROM addresses WHERE id::text = $1 AND user_id = $2 AND deleted_at IS NULL', [id, who.uid]);
      if (!own) throw notFound('Address not found');
      await t.query(`UPDATE addresses SET line1=$2, society=$3, line2=$4, city=$5, pincode=$6, landmark=$7, floor=$8, has_lift=$9, leave_at_door=$10,
        delivery_note=$11, lat=$12, lng=$13, accuracy_m=$14, label=$15 WHERE id = $1`, [own.id, ...vals]);
      return;
    }
    // a new address: it becomes the delivery address unless a plan or request is running on the current one
    const cur = await defaultAddress(t, who.uid);
    const busy = cur ? await liveOnAddress(t, who.uid, cur.id) : { plans: 0, requests: 0 };
    const makeDefault = body.makeDefault !== false && !(busy.plans || busy.requests);
    if (makeDefault) await t.query(`UPDATE addresses SET is_default = false WHERE user_id = $1 AND is_default`, [who.uid]);
    else if (busy.plans || busy.requests) notice = 'Saved. Deliveries stay at your current address while its plan is running.';
    await t.query(`INSERT INTO addresses(line1, society, line2, city, pincode, landmark, floor, has_lift, leave_at_door, delivery_note, lat, lng, accuracy_m, label, user_id, is_default)
                   VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14,$15,$16)`, [...vals, who.uid, makeDefault || !cur]);
  });
  const st = await customerState(who.uid);
  return notice ? { ...st, notice } : st;
});

route('GET', '/me/addresses', 'customer', async ({ who }) => {
  const rows = await db.many(`SELECT * FROM addresses WHERE user_id = $1 AND deleted_at IS NULL ORDER BY is_default DESC, created_at`, [who.uid]);
  return Promise.all(rows.map(async (a) => {
    const served = a.lat == null ? [] : await zonesForPoint(db, a.lat, a.lng);
    const live = await liveOnAddress(db, who.uid, a.id);
    return { id: a.id, label: a.label, isDefault: a.is_default, text: addrText(a), line1: a.line1, society: a.society, area: a.line2, city: a.city,
      pincode: a.pincode, landmark: a.landmark, floor: a.floor, hasLift: a.has_lift, leaveAtDoor: a.leave_at_door, lat: a.lat, lng: a.lng,
      needsPin: a.lat == null, suppliers: served.length, hasPlan: live.plans > 0 || live.requests > 0 };
  }));
});

route('POST', '/me/addresses/:id/select', 'customer', async ({ who, params }) => {
  await db.tx(async (t) => {
    const a = await t.one('SELECT * FROM addresses WHERE id::text = $1 AND user_id = $2 AND deleted_at IS NULL', [params.id, who.uid]);
    if (!a) throw notFound('Address not found');
    if (a.is_default) return;
    const cur = await defaultAddress(t, who.uid);
    if (cur) {
      const busy = await liveOnAddress(t, who.uid, cur.id);
      if (busy.plans || busy.requests) throw bad('plan_running', `Your plan delivers to ${cur.label}. Cancel it (or wait for it to end) before switching address.`);
    }
    await t.query('UPDATE addresses SET is_default = false WHERE user_id = $1 AND is_default', [who.uid]);
    await t.query('UPDATE addresses SET is_default = true WHERE id = $1', [a.id]);
  });
  return customerState(who.uid);
});

route('POST', '/me/addresses/:id/remove', 'customer', async ({ who, params }) => {
  const a = await db.one('SELECT * FROM addresses WHERE id::text = $1 AND user_id = $2 AND deleted_at IS NULL', [params.id, who.uid]);
  if (!a) throw notFound('Address not found');
  const live = await liveOnAddress(db, who.uid, a.id);
  if (live.plans || live.requests) throw bad('plan_running', 'A plan delivers to this address. Cancel it first.');
  if (a.is_default) throw bad('is_default', 'Choose another delivery address first, then remove this one.');
  await db.query('UPDATE addresses SET deleted_at = now() WHERE id = $1', [a.id]);
  return { ok: true };
});

route('GET', '/partners', 'customer', async ({ who }) => {
  const a = await defaultAddress(db, who.uid);
  if (!a) throw bad('address_required', 'Set your address first');
  if (a.lat == null) throw bad('pin_required', 'Set your home on the map first');
  const tier = await tierFor(a);
  const rows = await zonesForPoint(db, a.lat, a.lng);
  const list = await Promise.all(rows.map((p) => partnerDto(db, p, tier)));
  list.sort((x, y) => (x.acceptingNew !== y.acceptingNew ? (x.acceptingNew ? -1 : 1) : x.price - y.price || y.rating - x.rating));
  const waiting = await db.one('SELECT 1 FROM area_waitlist WHERE user_id = $1 AND address_id = $2 AND notified_at IS NULL', [who.uid, a.id]);
  return { served: list.length > 0, tier, partners: list, onWaitlist: !!waiting };
});

route('GET', '/partners/:id', 'customer', async ({ params, who }) => {
  const a = await defaultAddress(db, who.uid);
  const tier = await tierFor(a);
  const z = a && a.lat != null ? (await zonesForPoint(db, a.lat, a.lng, params.id))[0] : null;
  const p = z || await db.one('SELECT * FROM partners WHERE id = $1', [params.id]);
  if (!p) throw notFound('Supplier not found');
  return { partner: await partnerDto(db, p, tier), servesYou: !!z, packSizes: await setting('pack_sizes', [10, 20, 50]),
    platformFee: await num('platform_fee_paise', 1000), validityDays: await num('plan_validity_days', 60) };
});

route('POST', '/waitlist', 'customer', async ({ who }) => {
  const a = await defaultAddress(db, who.uid);
  if (!a) throw bad('address_required');
  if (a.lat == null) throw bad('pin_required', 'Set your home on the map first');
  await db.query(`INSERT INTO area_waitlist(user_id, address_id, lat, lng, pincode) VALUES ($1,$2,$3,$4,$5) ON CONFLICT DO NOTHING`, [who.uid, a.id, a.lat, a.lng, a.pincode]);
  return { ok: true };
});

route('POST', '/checkout/quote', 'customer', async ({ who, body }) => db.tx((t) => quoteV2(t, who.uid, body)));

// Buy a plan. Demo: payment is AUTHORIZED instantly, captured when the supplier accepts (Razorpay later).
route('POST', '/orders', 'customer', async ({ who, body }) => {
  const r = await db.tx(async (t) => {
    const q = await quoteV2(t, who.uid, body);
    if (body.expectTotal != null && Number(body.expectTotal) !== q.total) throw bad('price_changed', `The total is now ₹${q.total / 100}. Please check and pay again.`);
    return placeOrder(t, who.uid, q, { slotId: body.slotId, frequency: body.frequency, method: body.method, idempotencyKey: body.idempotencyKey,
      mandate: !!body.autopay, mandateMax: body.autopayMax ? Math.round(Number(body.autopayMax) * 100) : null });
  });
  return { ...(await customerState(who.uid)), placed: r };
});

route('POST', '/me/connection/cancel', 'customer', async ({ who }) => {
  await db.tx(async (t) => {
    const c = await t.one(`UPDATE partner_connections SET status = 'cancelled', responded_at = now() WHERE user_id = $1 AND status = 'requested' RETURNING order_id`, [who.uid]);
    if (!c) throw bad('nothing_to_cancel');
    await releaseHeldOrder(t, c.order_id);
  });
  return customerState(who.uid);
});

route('POST', '/me/connection/clear', 'customer', async ({ who }) => {
  await db.query(`UPDATE partner_connections SET end_reason = 'seen' WHERE user_id = $1 AND status IN ('declined','cancelled','expired') AND end_reason IS NULL`, [who.uid]);
  return customerState(who.uid);
});

async function releaseHeldOrder(t, orderId) {
  await t.query(`UPDATE orders SET status = 'cancelled' WHERE id = $1`, [orderId]);
  await t.query(`UPDATE payments SET status = 'refunded', failure_reason = 'authorization released' WHERE order_id = $1`, [orderId]);
  await t.query(`UPDATE subscriptions SET status = 'cancelled', cancelled_at = now(), cancel_reason = 'supplier did not accept' WHERE order_id = $1`, [orderId]);
  await t.query(`UPDATE credit_ledger SET state = 'void' WHERE order_id = $1 AND entry_type = 'used'`, [orderId]);
  await t.query(`UPDATE referrals SET friend_order_id = NULL WHERE friend_order_id = $1`, [orderId]);
}

route('PUT', '/me/schedule', 'customer', async ({ who, body }) => {
  const s = await db.one(`SELECT * FROM subscriptions WHERE user_id = $1 AND status IN ('active','paused','pending_payment') ORDER BY created_at DESC LIMIT 1`, [who.uid]);
  if (!s) throw bad('no_plan', 'Buy a plan first');
  if (s.plan_kind === 'pack') throw bad('pack_has_no_schedule', 'A jar pack has no schedule: tap "Send a jar" when you need one');
  const freq = ['daily', 'alternate', 'weekdays'].includes(body.frequency) ? body.frequency : 'daily';
  const slots = await db.many('SELECT id, starts::text, ends::text FROM delivery_slots WHERE partner_id = $1 AND is_active ORDER BY starts', [s.partner_id]);
  const slot = slots.find((x) => x.id === body.slotId) || slots.find((x) => slotLabel(x.starts, x.ends) === body.slot) || slots[0];
  const prev = await db.one('SELECT route_id FROM schedules WHERE subscription_id = $1 ORDER BY created_at DESC LIMIT 1', [s.id]);
  const from = s.status === 'pending_payment' ? addDays(istToday(), 1) : addDays(istToday(), istHour() >= 20 ? 2 : 1);
  await db.tx(async (t) => {
    await t.query(`UPDATE schedules SET effective_to = $2::date - 1 WHERE subscription_id = $1 AND (effective_to IS NULL OR effective_to >= $2::date) AND effective_from < $2::date`, [s.id, from]);
    await t.query(`DELETE FROM schedules WHERE subscription_id = $1 AND effective_from >= $2::date`, [s.id, from]);
    await t.query(`INSERT INTO schedules(subscription_id, frequency, weekdays, jars_per_delivery, slot_id, route_id, effective_from) VALUES ($1,$2,$3,$4,$5,$6,$7)`,
      [s.id, freq, freq === 'weekdays' ? (body.weekdays || [1, 3, 5]) : null, Math.min(5, Math.max(1, Number(body.jarsPerDelivery) || s.jars_per_delivery)), slot.id, prev && prev.route_id, from]);
  });
  return customerState(who.uid);
});

// Jar pack: ask for a jar (today if before 10 AM, else tomorrow).
route('POST', '/me/send-jar', 'customer', async ({ who, body }) => {
  const n = Math.min(5, Math.max(1, Number(body.jars) || 1));
  await db.tx(async (t) => {
    const s = await t.one(`SELECT * FROM subscriptions WHERE user_id = $1 AND status = 'active' AND plan_kind = 'pack' ORDER BY created_at DESC LIMIT 1 FOR UPDATE`, [who.uid]);
    if (!s) throw bad('no_pack', 'You have no active jar pack');
    const pending = await t.one(`SELECT COALESCE(sum(jars),0)::int AS n FROM deliveries WHERE subscription_id = $1 AND status IN ('scheduled','out_for_delivery')`, [s.id]);
    if (s.jars_used + pending.n + n > s.jars_total) throw bad('pack_empty', `Only ${s.jars_total - s.jars_used - pending.n} jar(s) left in your pack`);
    const day = istHour() < 10 ? istToday() : addDays(istToday(), 1);
    const slot = await t.one('SELECT id FROM delivery_slots WHERE partner_id = $1 AND is_active ORDER BY starts LIMIT 1', [s.partner_id]);
    const conn = await t.one(`SELECT route_id, rider_member_id FROM partner_connections WHERE user_id = $1 AND partner_id = $2 AND status = 'accepted' ORDER BY responded_at DESC LIMIT 1`, [who.uid, s.partner_id]);
    await t.query(`INSERT INTO deliveries(subscription_id, user_id, partner_id, member_id, route_id, address_id, delivery_date, slot_id, tier, jars, status, handover_code_hash, qr_nonce)
      VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,'scheduled','', encode(gen_random_bytes(12),'hex'))
      ON CONFLICT (subscription_id, delivery_date) WHERE subscription_id IS NOT NULL DO UPDATE SET jars = deliveries.jars + EXCLUDED.jars`,
    [s.id, who.uid, s.partner_id, conn && conn.rider_member_id, conn && conn.route_id, s.address_id, day, slot && slot.id, s.tier, n]);
    const p = await t.one('SELECT owner_user_id FROM partners WHERE id = $1', [s.partner_id]);
    await notify(t, p.owner_user_id, 'partner', 'Jar requested', `A jar-pack customer asked for ${n} jar(s) on ${day}.`);
  });
  return customerState(who.uid);
});

route('POST', '/me/skip', 'customer', async ({ who, body }) => {
  const s = await db.one(`SELECT * FROM subscriptions WHERE user_id = $1 AND status = 'active' ORDER BY created_at DESC LIMIT 1`, [who.uid]);
  if (!s) throw bad('no_plan');
  const day = String(body.date || '').slice(0, 10);
  const cutoff = addDays(istToday(), istHour() >= 20 ? 2 : 1);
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
  const days = Math.min((await num('max_pause_days_per_plan', 15)) - s.paused_days_used, Math.max(1, Number(body.days) || 1));
  if (days <= 0) throw bad('pause_limit', 'You have used all pause days for this plan');
  const from = body.from && String(body.from) > istToday() ? String(body.from).slice(0, 10) : addDays(istToday(), 1);
  await db.tx(async (t) => {
    await t.query(`INSERT INTO subscription_pauses(subscription_id, from_date, to_date, reason, actor, actor_id) VALUES ($1,$2,$2::date + $3 - 1,$4,'customer',$5)`, [s.id, from, days, body.reason || null, who.uid]);
    await t.query(`UPDATE subscriptions SET paused_days_used = paused_days_used + $2, ends_on = ends_on + $2 WHERE id = $1`, [s.id, days]);
  });
  return customerState(who.uid);
});

route('POST', '/me/cancel-plan', 'customer', async ({ who, body }) => {
  const res = await db.tx(async (t) => {
    const subs = await t.many(`SELECT * FROM subscriptions WHERE user_id = $1 AND status IN ('active','paused','queued') ORDER BY created_at`, [who.uid]);
    if (!subs.length) throw bad('no_plan', 'You have no plan to cancel');
    let cash = 0, credit = 0;
    for (const s of subs) { const r = await cancelPlan(t, s, body.reason); cash += r.cash; credit += r.credit; }
    await t.query(`UPDATE jar_holdings SET return_requested_at = now() WHERE user_id = $1 AND jars > 0`, [who.uid]);
    const p = await t.one('SELECT owner_user_id FROM partners WHERE id = $1', [subs[0].partner_id]);
    await notify(t, p.owner_user_id, 'partner', 'A customer cancelled', 'Collect their jars and mark them returned to refund the deposit.');
    await notify(t, who.uid, 'payment', 'Plan cancelled', `₹${cash / 100} refunded to your UPI/card${credit ? ` and ₹${credit / 100} returned as credit` : ''}. Your jar deposit comes back when the supplier collects the jars.`);
    return { cash, credit };
  });
  return { ...(await customerState(who.uid)), refund: res };
});

// AutoPay on/off for the current supplier (the customer approves a maximum per charge).
route('POST', '/me/autopay', 'customer', async ({ who, body }) => {
  await db.tx(async (t) => {
    const s = await t.one(`SELECT * FROM subscriptions WHERE user_id = $1 AND status IN ('active','paused','pending_payment') ORDER BY created_at DESC LIMIT 1`, [who.uid]);
    if (!s) throw bad('no_plan', 'Buy a plan first');
    if (body.on) {
      await ensureMandate(t, who.uid, s.partner_id, body.max ? Math.round(Number(body.max) * 100) : null);
      await t.query(`UPDATE subscriptions SET auto_renew = (plan_kind <> 'monthly_bill') WHERE user_id = $1 AND status IN ('active','paused','pending_payment','queued')`, [who.uid]);
      await scheduleRenewal(t, s.id);
    } else {
      if (s.plan_kind === 'monthly_bill') throw bad('autopay_required', 'The monthly bill needs AutoPay. Cancel the plan to stop it.');
      await t.query(`UPDATE autopay_mandates SET status = 'revoked', revoked_at = now() WHERE user_id = $1 AND status = 'active'`, [who.uid]);
      await t.query(`UPDATE subscriptions SET auto_renew = false WHERE user_id = $1 AND status IN ('active','paused','pending_payment','queued')`, [who.uid]);
      const open = await t.many(`UPDATE autopay_charges SET status = 'cancelled' WHERE user_id = $1 AND status IN ('scheduled','needs_approval') RETURNING breakdown`, [who.uid]);
      for (const c of open) if (c.breakdown.reservedCreditId) await t.query(`UPDATE credit_ledger SET state = 'void' WHERE id = $1`, [c.breakdown.reservedCreditId]);
    }
  });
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
  const orders = await db.many(`SELECT order_no, type, plan_kind, jar_count, subtotal, supplier_offer, platform_fee, promo_discount, credit_used, deposit, total, status, via_autopay, created_at
    FROM orders WHERE user_id = $1 ORDER BY created_at DESC LIMIT 30`, [who.uid]);
  const deliveries = await db.many(`SELECT id, delivery_date::text AS date, jars, status, delivered_at, left_at_door,
      EXISTS (SELECT 1 FROM delivery_photos ph WHERE ph.delivery_id = d.id) AS has_photo FROM deliveries d WHERE user_id = $1 ORDER BY delivery_date DESC LIMIT 60`, [who.uid]);
  const refunds = await db.many(`SELECT r.amount, r.reason, r.created_at FROM refunds r JOIN payments p ON p.id = r.payment_id JOIN orders o ON o.id = p.order_id WHERE o.user_id = $1 ORDER BY r.created_at DESC`, [who.uid]);
  const n = (v) => Number(v);
  return {
    orders: orders.map((o) => ({ orderNo: o.order_no, type: o.type, kind: o.plan_kind, jars: o.jar_count, subtotal: n(o.subtotal), supplierOffer: n(o.supplier_offer), fee: n(o.platform_fee),
      discount: n(o.promo_discount) + n(o.credit_used), deposit: n(o.deposit), total: n(o.total), status: o.status, autopay: o.via_autopay, date: fmtDate(o.created_at) })),
    deliveries: deliveries.map((d) => ({ id: d.id, date: d.date, jars: d.jars, status: d.status, leftAtDoor: d.left_at_door, hasPhoto: d.has_photo })),
    refunds: refunds.map((r) => ({ amount: n(r.amount), reason: r.reason, date: fmtDate(r.created_at) })),
  };
});

// Leave-at-door proof photo for the customer.
route('GET', '/me/deliveries/:id/photo', 'customer', async ({ who, params }) => {
  const ph = await db.one(`SELECT ph.mime, encode(ph.data, 'base64') AS b64 FROM delivery_photos ph JOIN deliveries d ON d.id = ph.delivery_id
                           WHERE d.id = $1 AND d.user_id = $2`, [params.id, who.uid]);
  if (!ph) throw notFound('No photo for this delivery');
  return { photo: `data:${ph.mime};base64,${ph.b64}` };
});

// ---------------- referral: one code per customer ----------------
route('POST', '/me/referral', 'customer', async ({ who, body }) => {
  await db.tx(async (t) => {
    const code = String(body.code || '').trim();
    const owner = await t.one('SELECT user_id FROM referral_accounts WHERE code = $1', [code]);
    if (!owner) throw bad('invalid_code', 'This referral code is not valid');
    if (owner.user_id === who.uid) throw bad('own_code', 'You cannot use your own code');
    if (await t.one('SELECT 1 FROM referrals WHERE friend_user_id = $1', [who.uid])) throw bad('already_referred', 'You already used a referral code');
    if (await t.one(`SELECT 1 FROM orders WHERE user_id = $1 AND status IN ('paid','created') LIMIT 1`, [who.uid])) throw bad('not_new', 'Referral codes are only for new customers');
    const mine = await defaultAddress(t, who.uid), theirs = await defaultAddress(t, owner.user_id);
    const same = mine && theirs && mine.lat != null && theirs.lat != null && distanceKm(mine.lat, mine.lng, theirs.lat, theirs.lng) < 0.03 &&
      String(mine.line1).toLowerCase().replace(/\s/g, '') === String(theirs.line1).toLowerCase().replace(/\s/g, '');
    await t.query(`INSERT INTO referrals(referrer_user_id, friend_user_id, status, block_reason) VALUES ($1, $2, $3, $4)`,
      [owner.user_id, who.uid, same ? 'blocked' : 'joined', same ? 'same_address' : null]);
    if (same) throw bad('same_address', 'Referral rewards are for a different home');
  });
  return customerState(who.uid);
});
// Old "levels" referral system was replaced by one code per customer.
route('POST', '/levels/give', 'customer', async () => { throw new HttpError(410, 'gone', 'Update the app: referrals now use a code'); });

// ---------------- delete account (Play Store requirement) ----------------
async function deleteUser(t, uid) {
  await t.query(`UPDATE users SET full_name = NULL, email = NULL, photo_url = NULL, status = 'deleted', deleted_at = now(), phone = 'deleted:' || id::text WHERE id = $1`, [uid]);
  await t.query(`UPDATE addresses SET deleted_at = now(), is_default = false, line1 = 'deleted', society = NULL, landmark = NULL, delivery_note = NULL WHERE user_id = $1`, [uid]);
  await t.query(`UPDATE business_profiles SET is_listed = false, status = 'removed' WHERE user_id = $1`, [uid]);
  await t.query(`DELETE FROM notifications WHERE user_id = $1`, [uid]);
}
route('POST', '/me/delete', 'customer', async ({ who, body }) => {
  if (body.confirm !== 'DELETE') throw bad('confirm', 'Type DELETE to confirm');
  const res = await db.tx(async (t) => {
    let cash = 0;
    const c = await t.one(`UPDATE partner_connections SET status = 'cancelled', responded_at = now() WHERE user_id = $1 AND status = 'requested' RETURNING order_id`, [who.uid]);
    if (c) { const o = await t.one('SELECT total FROM orders WHERE id = $1', [c.order_id]); cash += Number(o.total); await releaseHeldOrder(t, c.order_id); }
    for (const s of await t.many(`SELECT * FROM subscriptions WHERE user_id = $1 AND status IN ('active','paused','queued')`, [who.uid])) cash += (await cancelPlan(t, s, 'account deleted')).cash;
    await t.query(`UPDATE autopay_mandates SET status = 'revoked', revoked_at = now() WHERE user_id = $1 AND status = 'active'`, [who.uid]);
    const bal = await t.one('SELECT available FROM v_credit_balance WHERE user_id = $1', [who.uid]);
    if (bal && Number(bal.available) > 0) await t.query(`INSERT INTO credit_ledger(user_id, entry_type, state, amount, note) VALUES ($1, 'expired', 'available', $2, 'Account deleted')`, [who.uid, -Number(bal.available)]);
    await t.query(`UPDATE jar_holdings SET return_requested_at = now() WHERE user_id = $1 AND jars > 0`, [who.uid]);
    await deleteUser(t, who.uid);
    return { refunded: cash };
  });
  return { deleted: true, ...res };
});


// ---------------- business directory ----------------
route('GET', '/business/categories', 'customer', async () =>
  db.many(`SELECT c.id, c.name, c.icon, (SELECT count(*)::int FROM business_profiles b WHERE b.category_id = c.id AND b.is_listed AND b.status = 'live') AS count
           FROM business_categories c WHERE c.is_active ORDER BY c.sort_order, c.id`));

route('GET', '/business', 'customer', async ({ query, who }) => {
  const me = await db.one('SELECT lat, lng FROM addresses WHERE user_id = $1 AND is_default AND deleted_at IS NULL', [who.uid]);
  const rows = await db.many(`SELECT b.id, b.name, c.name AS category, a.lat, a.lng, b.contact_phone, b.whatsapp_phone,
      COALESCE((SELECT round(avg(stars)::numeric, 1) FROM business_ratings r WHERE r.business_id = b.id), 0) AS rating,
      (SELECT count(*)::int FROM business_ratings r WHERE r.business_id = b.id) AS rating_count
    FROM business_profiles b JOIN business_categories c ON c.id = b.category_id LEFT JOIN addresses a ON a.id = b.address_id
    WHERE b.is_listed AND b.status = 'live' AND ($1::int IS NULL OR b.category_id = $1) AND ($2::text IS NULL OR b.name ILIKE '%' || $2 || '%')
    ORDER BY b.name`, [query.category ? Number(query.category) : null, query.q || null]);
  return rows.map((b) => ({ id: b.id, name: b.name, category: b.category, rating: Number(b.rating), ratingCount: b.rating_count || 0,
    phone: (b.contact_phone || '').replace('+91', ''), whatsapp: (b.whatsapp_phone || b.contact_phone || '').replace('+91', ''),
    km: me && me.lat != null && b.lat != null ? Math.round(distanceKm(me.lat, me.lng, b.lat, b.lng) * 10) / 10 : null }));
});

route('GET', '/business/:id', 'customer', async ({ params, who }) => {
  const b = await db.one(`SELECT b.*, c.name AS category, a.line1, a.line2, a.city, a.pincode, a.lat, a.lng FROM business_profiles b
    JOIN business_categories c ON c.id = b.category_id LEFT JOIN addresses a ON a.id = b.address_id
    WHERE (b.id::text = $1 OR ($1 = 'mine' AND b.user_id = $2)) LIMIT 1`, [params.id, who.uid]);
  if (!b) throw notFound('Business not found');
  await db.query('UPDATE business_profiles SET views_count = views_count + 1 WHERE id = $1', [b.id]);
  return { id: b.id, name: b.name, category: b.category, description: b.description, phone: b.contact_phone, whatsapp: b.whatsapp_phone,
    address: [b.line1, b.line2, b.city, b.pincode].filter(Boolean).join(', '), hours: b.hours || [], listed: b.is_listed, lat: b.lat, lng: b.lng,
    ...(await db.one(`SELECT COALESCE(round(avg(stars)::numeric, 1), 0)::float8 AS rating, count(*)::int AS "ratingCount" FROM business_ratings WHERE business_id = $1`, [b.id])) };
});

// Rate a listed business (1-5 stars, one rating per customer) and report a listing (Play Store: user content must be reportable).
route('POST', '/business/:id/rate', 'customer', async ({ who, params, body }) => {
  const stars = Math.round(Number(body.stars));
  if (!(stars >= 1 && stars <= 5)) throw bad('stars', 'Choose 1 to 5 stars');
  const b = await db.one(`SELECT id, user_id FROM business_profiles WHERE id::text = $1 AND status = 'live'`, [params.id]);
  if (!b) throw notFound('Business not found');
  if (b.user_id === who.uid) throw bad('own_business', 'You cannot rate your own business');
  await db.query(`INSERT INTO business_ratings(business_id, user_id, stars) VALUES ($1,$2,$3)
                  ON CONFLICT (business_id, user_id) DO UPDATE SET stars = EXCLUDED.stars, created_at = now()`, [b.id, who.uid, stars]);
  return { ok: true };
});
route('POST', '/business/:id/report', 'customer', async ({ who, params, body }) => {
  const reasons = ['wrong_details', 'fake_or_spam', 'offensive', 'closed', 'other'];
  const reason = reasons.includes(body.reason) ? body.reason : 'other';
  const b = await db.one(`SELECT id FROM business_profiles WHERE id::text = $1`, [params.id]);
  if (!b) throw notFound('Business not found');
  await db.query(`INSERT INTO business_reports(business_id, reporter_id, reason, note) VALUES ($1,$2,$3,$4)`, [b.id, who.uid, reason, String(body.note || '').slice(0, 500) || null]);
  // three open reports from different people hide the listing until an admin checks it
  const n = await db.one(`SELECT count(DISTINCT reporter_id)::int AS n FROM business_reports WHERE business_id = $1 AND resolved_at IS NULL`, [b.id]);
  if (n.n >= 3) await db.query(`UPDATE business_profiles SET is_listed = false WHERE id = $1`, [b.id]);
  return { ok: true };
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

// ================================================================= SERVED ZONES
// Zones where at least one active supplier delivers (shown on the customer's map).
// ================================================================= ADDRESS FROM MAP PIN (reverse geocoding)
// The app sends the pin; we return area / city / pincode (and road, building or society when known).
// Provider: Google Geocoding when GOOGLE_MAPS_KEY is set (best data, paid after the free credit),
// otherwise OpenStreetMap Nominatim (free, fair use: max 1 request a second, results cached).
const geoCache = new Map(); // "lat,lng" rounded to ~10 m -> { at, value }
const GEO_TTL = 30 * 24 * 3600e3;
let nominatimNext = 0; // earliest time for the next Nominatim call (1 per second)
const clean = (v) => (v == null ? '' : String(v).trim());
function fromNominatim(j) {
  const a = j.address || {};
  const society = clean(a.building || a.residential || a.apartments || a.house_name || a.amenity || a.commercial
    || (['building', 'residential', 'apartments', 'house'].includes(j.type) || j.category === 'building' ? j.name : ''));
  return {
    society,
    road: clean(a.road || a.pedestrian || a.street),
    area: clean(a.suburb || a.neighbourhood || a.quarter || a.city_district || a.hamlet || a.village),
    city: clean(a.city || a.town || a.municipality || (a.state_district || '').replace(/ district$/i, '') || a.village || a.county).replace(/ (taluka|tehsil)$/i, ''),
    state: clean(a.state),
    pincode: /^\d{6}$/.test(clean(a.postcode).replace(/\s/g, '')) ? clean(a.postcode).replace(/\s/g, '') : '',
  };
}
function fromGoogle(j) {
  const r = (j.results || [])[0];
  if (!r) return null;
  const pick = (...types) => {
    for (const res of j.results.slice(0, 4)) for (const t of types) {
      const c = (res.address_components || []).find((x) => x.types.includes(t));
      if (c) return c.long_name;
    }
    return '';
  };
  return {
    society: clean(pick('premise', 'subpremise', 'establishment', 'point_of_interest')),
    road: clean(pick('route')),
    area: clean(pick('sublocality_level_2', 'sublocality_level_1', 'sublocality', 'neighborhood')),
    city: clean(pick('locality', 'administrative_area_level_3', 'administrative_area_level_2')),
    state: clean(pick('administrative_area_level_1')),
    pincode: clean(pick('postal_code')),
  };
}
async function reverseGeocode(lat, lng) {
  const key = `${lat.toFixed(4)},${lng.toFixed(4)}`;
  const hit = geoCache.get(key);
  if (hit && Date.now() - hit.at < GEO_TTL) return hit.value;
  let value = null;
  const gkey = process.env.GOOGLE_MAPS_KEY;
  if (gkey) {
    const r = await fetch(`https://maps.googleapis.com/maps/api/geocode/json?latlng=${lat},${lng}&language=en&region=in&key=${encodeURIComponent(gkey)}`,
      { signal: AbortSignal.timeout(8000) });
    const j = await r.json();
    if (j.status === 'OK') value = { ...fromGoogle(j), source: 'google' };
  }
  if (!value) {
    const wait = nominatimNext - Date.now();
    nominatimNext = Math.max(Date.now(), nominatimNext) + 1100;
    if (wait > 0) await new Promise((res) => setTimeout(res, wait));
    const r = await fetch(`https://nominatim.openstreetmap.org/reverse?format=jsonv2&lat=${lat}&lon=${lng}&zoom=18&addressdetails=1&accept-language=en`,
      { headers: { 'User-Agent': 'JalLink/0.2 (water delivery app; https://github.com/RitulKevadiya17/Jal)' }, signal: AbortSignal.timeout(8000) });
    if (!r.ok) throw new Error('nominatim ' + r.status);
    value = { ...fromNominatim(await r.json()), source: 'openstreetmap' };
  }
  value.label = [value.society, value.road, value.area, value.city, value.pincode].filter(Boolean).filter((x, i, all) => all.indexOf(x) === i).join(', ');
  if (geoCache.size > 5000) geoCache.delete(geoCache.keys().next().value);
  geoCache.set(key, { at: Date.now(), value });
  return value;
}
route('GET', '/geo/reverse', 'any', async ({ query }) => {
  const lat = Number(query.lat), lng = Number(query.lng);
  if (!(Math.abs(lat) <= 90 && Math.abs(lng) <= 180) || (lat === 0 && lng === 0)) throw bad('pin', 'Bad map position');
  const suppliers = (await zonesForPoint(db, lat, lng)).length; // how many suppliers deliver to this pin
  try {
    return { ...(await reverseGeocode(lat, lng)), suppliers };
  } catch (e) {
    console.error('reverse geocode failed', e.message);
    return { society: '', road: '', area: '', city: '', state: '', pincode: '', label: '', source: 'none', suppliers };
  }
});

// Search a place by name (area, street, society). Searched when the person presses Search, never on each
// key press (OpenStreetMap's rules forbid search-as-you-type). Results near the given point come first.
const searchCache = new Map();
route('GET', '/geo/search', 'any', async ({ query }) => {
  const q = String(query.q || '').trim().slice(0, 120);
  if (q.length < 3) throw bad('query', 'Type at least 3 letters');
  const nearLat = Number(query.lat), nearLng = Number(query.lng);
  const near = isFinite(nearLat) && isFinite(nearLng) && (nearLat || nearLng);
  const key = `${q.toLowerCase()}|${near ? nearLat.toFixed(2) + ',' + nearLng.toFixed(2) : ''}`;
  const hit = searchCache.get(key);
  if (hit && Date.now() - hit.at < GEO_TTL) return hit.value;
  let results = [];
  try {
    const gkey = process.env.GOOGLE_MAPS_KEY;
    if (gkey) {
      const bounds = near ? `&bounds=${nearLat - 0.3},${nearLng - 0.3}|${nearLat + 0.3},${nearLng + 0.3}` : '';
      const r = await fetch(`https://maps.googleapis.com/maps/api/geocode/json?address=${encodeURIComponent(q)}&region=in&components=country:IN&language=en${bounds}&key=${encodeURIComponent(gkey)}`,
        { signal: AbortSignal.timeout(8000) });
      const j = await r.json();
      results = (j.results || []).slice(0, 6).map((x) => {
        const parts = x.formatted_address.split(', ');
        return { title: parts[0], subtitle: parts.slice(1).join(', '), lat: x.geometry.location.lat, lng: x.geometry.location.lng };
      });
    } else {
      const wait = nominatimNext - Date.now();
      nominatimNext = Math.max(Date.now(), nominatimNext) + 1100;
      if (wait > 0) await new Promise((res) => setTimeout(res, wait));
      const box = near ? `&viewbox=${nearLng - 0.3},${nearLat + 0.3},${nearLng + 0.3},${nearLat - 0.3}` : '';
      const r = await fetch(`https://nominatim.openstreetmap.org/search?format=jsonv2&q=${encodeURIComponent(q)}&countrycodes=in&addressdetails=1&limit=6&accept-language=en${box}`,
        { headers: { 'User-Agent': 'JalLink/0.2 (water delivery app; https://github.com/RitulKevadiya17/Jal)' }, signal: AbortSignal.timeout(8000) });
      if (!r.ok) throw new Error('nominatim ' + r.status);
      results = (await r.json()).map((x) => {
        const a = fromNominatim(x);
        const title = clean(x.name) || a.society || a.road || a.area || a.city;
        const subtitle = [a.road, a.area, a.city, a.pincode].filter(Boolean).filter((v) => v !== title).join(', ');
        return { title, subtitle, lat: Number(x.lat), lng: Number(x.lon) };
      }).filter((x) => x.title);
    }
  } catch (e) {
    console.error('place search failed', e.message);
    return { results: [], error: 'Search is not available right now. Move the map to your building instead.' };
  }
  const value = { results };
  if (searchCache.size > 2000) searchCache.delete(searchCache.keys().next().value);
  searchCache.set(key, { at: Date.now(), value });
  return value;
});

route('GET', '/areas', 'any', async () => {
  const rows = await db.many(`SELECT a.id, a.name, a.center_lat, a.center_lng, a.radius_m, p.business_name
    FROM partner_service_areas a JOIN partners p ON p.id = a.partner_id
    WHERE a.status = 'approved' AND a.kind = 'circle' AND p.status = 'active' ORDER BY a.created_at`);
  return rows.map((r) => ({ id: r.id, name: r.name, supplier: r.business_name, lat: r.center_lat, lng: r.center_lng, radiusM: r.radius_m }));
});

// ================================================================= SUPPLIER SIGN-UP
const rupees = (v) => Math.round(Number(v) * 100);

// A zone: centre pin + radius, with a price per 20 L jar (normal, and upper floor without a lift).
async function checkArea(a) {
  const name = String((a && a.name) || '').trim();
  const lat = Number(a && a.lat), lng = Number(a && a.lng);
  const r = Math.round(Number(a && (a.radiusKm != null ? a.radiusKm * 1000 : a.radiusM)));
  const pn = rupees(a && a.priceNormal), pp = rupees(a && (a.pricePremium != null ? a.pricePremium : a.priceNormal));
  const rmin = Number(await setting('zone_radius_min_m', 300)), rmax = Number(await setting('zone_radius_max_m', 15000));
  if (name.length < 2) throw bad('area_name', 'Give each delivery zone a name');
  if (!(a && a.lat != null && a.lng != null && isFinite(lat) && isFinite(lng) && Math.abs(lat) <= 90 && Math.abs(lng) <= 180)) throw bad('area_pin', `Put the centre of ${name} on the map`);
  if (!(r >= rmin && r <= rmax)) throw bad('area_radius', `Zone size must be ${rmin / 1000}–${rmax / 1000} km`);
  if (!(pn >= 500 && pn <= 50000)) throw bad('price', `Price per jar in ${name} must be ₹5–₹500`);
  if (!(pp >= pn && pp <= 50000)) throw bad('price', `Upper-floor price in ${name} must be at least the normal price`);
  const pincode = String((a && a.pincode) || '').trim();
  return { name, city: String((a && a.city) || '').trim() || null, lat, lng, radiusM: r, priceNormal: pn, pricePremium: pp, pincodes: /^[1-9]\d{5}$/.test(pincode) ? [pincode] : [] };
}
async function insertArea(t, partnerId, a, routeId) {
  return t.one(`INSERT INTO partner_service_areas(partner_id, name, city, kind, center_lat, center_lng, radius_m, pincodes, price_normal, price_premium, route_id, status, approved_at)
                VALUES ($1, $2, $3, 'circle', $4, $5, $6, $7::text[], $8, $9, $10, 'approved', now()) RETURNING id`,
  [partnerId, a.name, a.city, a.lat, a.lng, a.radiusM, a.pincodes, a.priceNormal, a.pricePremium, routeId]);
}
// Anyone waiting inside the new zone hears about it.
async function notifyWaitlist(t, business, a) {
  await t.query(`WITH hit AS (UPDATE area_waitlist SET notified_at = now()
                   WHERE notified_at IS NULL AND lat IS NOT NULL AND distance_m(lat, lng, $2, $3) <= $4 RETURNING user_id)
                 INSERT INTO notifications(user_id, category, title, body)
                 SELECT DISTINCT user_id, 'partner', 'A water supplier now delivers to you', $1::text || ' started delivering in your area. Open JalLink to see the price.' FROM hit`,
  [business, a.lat, a.lng, a.radiusM]);
}
const isOwner = async (who) => { const me = await db.one('SELECT role, route_id FROM partner_members WHERE id = $1', [who.mid]); return me && me.role === 'owner' ? me : null; };
const ownerOnly = async (who) => { const me = await isOwner(who); if (!me) throw new HttpError(403, 'owner_only', 'Only the owner can change this'); return me; };

// Suggested values for the sign-up form.
route('GET', '/partner/setup', 'partner-setup', async ({ who }) => {
  const u = await db.one('SELECT full_name, phone FROM users WHERE id = $1', [who.uid]);
  return {
    name: u.full_name || '', phone: u.phone,
    suggested: { priceNormal: 20, pricePremium: 23, jarDeposit: 150, radiusKm: 2 },
    radiusKm: [1, 2, 3, 5], slots: ['07:00-09:00', '09:00-11:00', '17:00-19:00'],
    commissionPct: Number(await setting('commission_pct', 3)), premiumFromFloor: Number(await setting('premium_from_floor', 2)),
  };
});

route('POST', '/partner/register', 'partner-setup', async ({ who, body }) => {
  if (who.pid) throw bad('already_registered', 'This number already has a delivery business.');
  const name = String(body.name || '').trim(), business = String(body.businessName || '').trim() || name;
  if (name.length < 2) throw bad('name', 'Enter your name');
  if (!Array.isArray(body.areas) || !body.areas.length) throw bad('areas', 'Add at least one delivery zone');
  const areas = [];
  for (const a of body.areas) areas.push(await checkArea(a));
  const slots = (Array.isArray(body.slots) && body.slots.length ? body.slots : ['07:00-09:00']).map((x) => String(x).split('-'));
  for (const [a, b] of slots) if (!/^\d\d:\d\d$/.test(a) || !/^\d\d:\d\d$/.test(b) || b <= a) throw bad('slots', 'Check your delivery time slots');
  const deposit = rupees(body.jarDeposit || 0);
  if (!(deposit >= 0 && deposit <= 100000)) throw bad('deposit', 'Jar deposit must be ₹0–₹1,000');
  const ids = await db.tx(async (t) => {
    if (await t.one('SELECT 1 FROM partners WHERE owner_user_id = $1', [who.uid])) throw bad('already_registered', 'This number already has a delivery business.');
    await t.query('UPDATE users SET full_name = $2, updated_at = now() WHERE id = $1', [who.uid, name]);
    await t.query(`INSERT INTO user_roles(user_id, role) VALUES ($1, 'partner_owner') ON CONFLICT DO NOTHING`, [who.uid]);
    const p = await t.one(`INSERT INTO partners(owner_user_id, business_name, code, status, water_source, accepting_new, approved_at, jar_deposit)
                           VALUES ($1, $2, 'JLDP' || nextval('partner_code_seq'), 'active', $3, true, now(), $4) RETURNING id, code`,
    [who.uid, business, String(body.waterSource || '').trim() || null, deposit]);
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
    if (body.bank && body.bank.accountLast4) {
      await t.query(`INSERT INTO bank_accounts(partner_id, holder_name, bank_name, account_last4, account_token, ifsc, verified)
                     VALUES ($1, $2, $3, $4, 'tok_demo_' || $4, upper($5), true)`,
      [p.id, body.bank.holder || name, body.bank.name || 'Bank', String(body.bank.accountLast4).slice(-4), body.bank.ifsc || 'DEMO0000000']);
    }
    for (const a of areas) await notifyWaitlist(t, business, a);
    return { pid: p.id, mid: m.id };
  });
  const next = { uid: who.uid, role: 'partner', pid: ids.pid, mid: ids.mid };
  return { token: sign(next), state: await partnerState(next) };
});

// Owner adds, edits or removes zones. A price change applies to new plans and renewals only.
route('POST', '/partner/areas', 'partner', async ({ who, body }) => {
  const me = await ownerOnly(who);
  const a = await checkArea(body);
  await db.tx(async (t) => {
    await insertArea(t, who.pid, a, me.route_id);
    const p = await t.one('SELECT business_name FROM partners WHERE id = $1', [who.pid]);
    await notifyWaitlist(t, p.business_name, a);
  });
  return partnerState(who);
});
route('POST', '/partner/areas/:id/update', 'partner', async ({ who, params, body }) => {
  await ownerOnly(who);
  await db.tx(async (t) => {
    const cur = await t.one(`SELECT * FROM partner_service_areas WHERE id = $1 AND partner_id = $2 AND status = 'approved'`, [params.id, who.pid]);
    if (!cur) throw notFound('Zone not found');
    const a = await checkArea({ name: body.name || cur.name, lat: body.lat ?? cur.center_lat, lng: body.lng ?? cur.center_lng,
      radiusM: body.radiusKm != null ? body.radiusKm * 1000 : cur.radius_m, priceNormal: body.priceNormal ?? Number(cur.price_normal) / 100,
      pricePremium: body.pricePremium ?? Number(cur.price_premium) / 100, city: cur.city });
    await t.query(`UPDATE partner_service_areas SET name = $2, center_lat = $3, center_lng = $4, radius_m = $5, price_normal = $6, price_premium = $7 WHERE id = $1`,
      [cur.id, a.name, a.lat, a.lng, a.radiusM, a.priceNormal, a.pricePremium]);
    if (a.priceNormal !== Number(cur.price_normal) || a.pricePremium !== Number(cur.price_premium)) {
      const p = await t.one('SELECT business_name FROM partners WHERE id = $1', [who.pid]);
      const subs = await t.many(`SELECT DISTINCT user_id FROM subscriptions WHERE area_id = $1 AND status IN ('active','paused') AND (auto_renew OR plan_kind = 'monthly_bill')`, [cur.id]);
      for (const s of subs) await notify(t, s.user_id, 'partner', `${p.business_name} changed the price`,
        `New price ₹${a.priceNormal / 100} per jar (upper floor ₹${a.pricePremium / 100}) from your next plan. Your current plan keeps its price.`);
    }
  });
  return partnerState(who);
});
route('POST', '/partner/areas/:id/remove', 'partner', async ({ who, params }) => {
  await ownerOnly(who);
  const n = await db.one(`SELECT count(*)::int AS n FROM partner_service_areas WHERE partner_id = $1 AND status = 'approved'`, [who.pid]);
  if (n.n <= 1) throw bad('last_area', 'Keep at least one delivery zone');
  await db.tx(async (t) => {
    await t.query(`UPDATE partner_service_areas SET status = 'paused', updated_at = now() WHERE id = $1 AND partner_id = $2`, [params.id, who.pid]);
    const reqs = await t.many(`UPDATE partner_connections SET status = 'declined', responded_at = now(), decline_reason = 'outside_area'
                               WHERE area_id = $1 AND status = 'requested' RETURNING order_id, user_id`, [params.id]);
    for (const r of reqs) { await releaseHeldOrder(t, r.order_id); await notify(t, r.user_id, 'partner', 'Supplier stopped serving your area', 'Your payment hold has been released. Choose another supplier.'); }
  });
  return partnerState(who);
});

// Business settings: jar deposit for new customers, taking new customers or not.
route('POST', '/partner/settings', 'partner', async ({ who, body }) => {
  await ownerOnly(who);
  if (body.jarDeposit != null) {
    const d = rupees(body.jarDeposit);
    if (!(d >= 0 && d <= 100000)) throw bad('deposit', 'Jar deposit must be ₹0–₹1,000');
    await db.query('UPDATE partners SET jar_deposit = $2 WHERE id = $1', [who.pid, d]);
  }
  if (body.acceptingNew != null) await db.query('UPDATE partners SET accepting_new = $2 WHERE id = $1', [who.pid, !!body.acceptingNew]);
  return partnerState(who);
});

// Supplier offers (the supplier pays for them).
route('POST', '/partner/offers', 'partner', async ({ who, body }) => {
  await ownerOnly(who);
  const kind = body.kind === 'percent' ? 'percent' : 'flat_per_jar';
  const value = kind === 'percent' ? Math.round(Number(body.value)) : rupees(body.value);
  if (kind === 'percent' && !(value >= 1 && value <= 50)) throw bad('offer', 'A percent offer must be 1–50%');
  if (kind === 'flat_per_jar' && !(value >= 100 && value <= 5000)) throw bad('offer', 'Off per jar must be ₹1–₹50');
  const minJars = Math.max(0, Math.round(Number(body.minJars) || 0));
  const title = String(body.title || '').trim() || (kind === 'percent' ? `${value}% off` : `₹${value / 100} off per jar`) + (minJars ? ` on ${minJars}+ jars` : '') + (body.firstPlanOnly ? ' (first plan)' : '');
  await db.query(`INSERT INTO partner_offers(partner_id, title, kind, value, min_jars, first_plan_only) VALUES ($1,$2,$3,$4,$5,$6)`, [who.pid, title, kind, value, minJars, !!body.firstPlanOnly]);
  return partnerState(who);
});
route('POST', '/partner/offers/:id/remove', 'partner', async ({ who, params }) => {
  await ownerOnly(who);
  await db.query('UPDATE partner_offers SET is_active = false WHERE id = $1 AND partner_id = $2', [params.id, who.pid]);
  return partnerState(who);
});

// Jars collected back from a customer: refund the deposit for the jars returned in good condition.
route('POST', '/partner/jars-returned', 'partner', async ({ who, body }) => {
  const res = await db.tx(async (t) => {
    const h = await t.one('SELECT * FROM jar_holdings WHERE user_id = $1 AND partner_id = $2 FOR UPDATE', [body.customerId, who.pid]);
    if (!h || h.jars <= 0) throw bad('no_jars', 'This customer has none of your jars');
    const returned = Math.min(h.jars, Math.max(0, Math.round(Number(body.jars) || h.jars)));
    const damaged = Math.min(returned, Math.max(0, Math.round(Number(body.damaged) || 0)));
    const perJar = h.jars ? Math.round(Number(h.deposit_paid) / h.jars) : 0;
    const back = perJar * (returned - damaged), kept = perJar * damaged;
    await t.query(`UPDATE jar_holdings SET jars = jars - $3, deposit_paid = GREATEST(0, deposit_paid - $4), return_requested_at = NULL, updated_at = now()
                   WHERE user_id = $1 AND partner_id = $2`, [body.customerId, who.pid, returned, back + kept]);
    const pay = await t.one(`SELECT p.id FROM payments p JOIN orders o ON o.id = p.order_id WHERE o.user_id = $1 AND o.partner_id = $2 AND o.deposit > 0 ORDER BY o.created_at DESC LIMIT 1`, [body.customerId, who.pid]);
    if (back > 0 && pay) await t.query(`INSERT INTO refunds(payment_id, amount, reason, status, created_by_actor, created_by_id) VALUES ($1,$2,$3,'processed','partner',$4)`,
      [pay.id, back, `Jar deposit: ${returned - damaged} jar(s) returned`, who.uid]);
    await notify(t, body.customerId, 'payment', 'Jar deposit refunded', `₹${back / 100} for ${returned - damaged} jar(s)${damaged ? `; ₹${kept / 100} kept for ${damaged} damaged or missing jar(s)` : ''}.`);
    return { refunded: back, kept };
  });
  return { ...(await partnerState(who)), depositRefund: res };
});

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

// ================================================================= SUPPLIER
async function partnerState(who) {
  await db.query('SELECT expire_partner_requests(), release_partner_earnings()');
  await autopaySafe();
  const today = istToday();
  await db.query('SELECT generate_deliveries($1, $2::date), generate_deliveries($1, $2::date + 1)', [who.pid, today]);
  const p = await db.one('SELECT * FROM partners WHERE id = $1', [who.pid]);
  const me = await db.one(`SELECT m.*, u.full_name, u.phone, r.name AS route_name, v.model AS vehicle_model, v.reg_number
    FROM partner_members m JOIN users u ON u.id = m.user_id LEFT JOIN routes r ON r.id = m.route_id LEFT JOIN vehicles v ON v.id = r.vehicle_id
    WHERE m.id = $1`, [who.mid]);
  const owner = me.role === 'owner';
  const rows = await db.many(`SELECT d.*, u.full_name, a.line1, a.society, a.line2, a.landmark, a.floor, a.has_lift, a.leave_at_door, a.city, a.lat, a.lng,
      s.jars_total, s.jars_used, s.plan_kind,
      (SELECT min(x.delivery_date) FROM deliveries x WHERE x.subscription_id = d.subscription_id) = d.delivery_date AS is_first,
      COALESCE(h.jars, 0) AS jars_home
    FROM deliveries d JOIN users u ON u.id = d.user_id JOIN addresses a ON a.id = d.address_id LEFT JOIN subscriptions s ON s.id = d.subscription_id
    LEFT JOIN jar_holdings h ON h.user_id = d.user_id AND h.partner_id = d.partner_id
    WHERE d.partner_id = $1 AND d.delivery_date = $2 AND ($3 OR d.member_id = $4)
    ORDER BY d.slot_id, d.created_at`, [who.pid, today, owner, who.mid]);
  const stopStatus = { scheduled: 'pending', out_for_delivery: 'pending', delivered: 'processing', completed: 'done', issue: 'issue', skipped: 'skipped', failed: 'skipped', cancelled: 'skipped' };
  const stops = rows.map((d, i) => ({
    id: d.id, no: i + 1, customerId: d.user_id, customer: d.full_name || 'Customer', initials: initials(d.full_name), tier: d.tier, cans: d.jars,
    address: [d.line1, d.society, d.line2 || d.city].filter(Boolean).join(' · '), status: stopStatus[d.status] || 'pending', lat: d.lat, lng: d.lng,
    time: d.delivered_at ? hhmm(d.delivered_at) : null, leaveAtDoor: d.leave_at_door, kind: d.plan_kind, emptiesExpected: Math.min(d.jars_home, d.jars),
    note: [d.is_first ? 'NEW customer · first delivery' : null, d.leave_at_door ? 'Leave at door (photo)' : null, d.landmark ? `Landmark: ${d.landmark}` : null,
      d.floor ? `Floor ${d.floor}${d.has_lift ? ' · lift' : ' · no lift'}` : 'Ground floor'].filter(Boolean).join(' · '),
    jarsLeft: d.plan_kind === 'monthly_bill' ? null : (d.jars_total != null ? d.jars_total - d.jars_used : 0), isNew: d.is_first,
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
  const requests = owner ? await db.many(`SELECT c.id, c.respond_by, c.requested_at, u.full_name, a.line1, a.society, a.line2, a.city, a.floor, a.has_lift, a.landmark,
        s.tier, s.jars_total, s.plan_kind, s.jars_per_delivery, s.price_per_jar, o.total, o.subtotal, o.supplier_offer, z.name AS zone
      FROM partner_connections c JOIN users u ON u.id = c.user_id JOIN addresses a ON a.id = c.address_id
      LEFT JOIN orders o ON o.id = c.order_id LEFT JOIN subscriptions s ON s.order_id = c.order_id LEFT JOIN partner_service_areas z ON z.id = c.area_id
      WHERE c.partner_id = $1 AND c.status = 'requested' ORDER BY c.requested_at`, [who.pid]) : [];
  const starting = await db.many(`SELECT u.full_name, a.line1, a.floor, ru.full_name AS rider, c.first_delivery_on::text AS first
      FROM partner_connections c JOIN users u ON u.id = c.user_id JOIN addresses a ON a.id = c.address_id
      LEFT JOIN partner_members m ON m.id = c.rider_member_id LEFT JOIN users ru ON ru.id = m.user_id
      WHERE c.partner_id = $1 AND c.status = 'accepted' AND c.first_delivery_on > $2::date ORDER BY c.first_delivery_on`, [who.pid, today]);
  const customers = owner ? await db.many(`SELECT s.user_id, u.full_name, s.plan_kind, s.status::text AS status, s.jars_total, s.jars_used, s.price_per_jar, s.auto_renew,
        COALESCE(h.jars, 0) AS jars_home, COALESCE(h.deposit_paid, 0) AS deposit_paid, h.return_requested_at
      FROM subscriptions s JOIN users u ON u.id = s.user_id LEFT JOIN jar_holdings h ON h.user_id = s.user_id AND h.partner_id = s.partner_id
      WHERE s.partner_id = $1 AND s.status IN ('active','paused','queued')
      UNION ALL
      SELECT h.user_id, u.full_name, NULL, 'ended', 0, 0, 0, false, h.jars, h.deposit_paid, h.return_requested_at
      FROM jar_holdings h JOIN users u ON u.id = h.user_id
      WHERE h.partner_id = $1 AND h.jars > 0 AND NOT EXISTS (SELECT 1 FROM subscriptions s WHERE s.user_id = h.user_id AND s.partner_id = $1 AND s.status IN ('active','paused','queued'))`, [who.pid]) : [];
  const bank = await db.one('SELECT bank_name, account_last4, holder_name, ifsc, verified FROM bank_accounts WHERE partner_id = $1 AND is_primary LIMIT 1', [who.pid]);
  const month = await db.one(`SELECT COALESCE(sum(jars), 0)::int AS n FROM deliveries WHERE partner_id = $1 AND status IN ('delivered','completed')
    AND date_trunc('month', delivery_date) = date_trunc('month', $2::date)`, [who.pid, today]);
  const invites = owner ? await db.many(`SELECT id, name, phone, created_at FROM partner_invites
      WHERE partner_id = $1 AND accepted_at IS NULL AND cancelled_at IS NULL ORDER BY created_at DESC`, [who.pid]) : [];
  const areas = await db.many(`SELECT a.id, a.name, a.city, a.center_lat, a.center_lng, a.radius_m, a.price_normal, a.price_premium,
      (SELECT count(*)::int FROM subscriptions s WHERE s.area_id = a.id AND s.status IN ('active','paused')) AS customers
    FROM partner_service_areas a WHERE a.partner_id = $1 AND a.status = 'approved' ORDER BY a.created_at`, [who.pid]);
  const offers = await offersFor(db, who.pid);
  const demand = owner ? await db.many(`SELECT round(w.lat::numeric, 3)::float8 AS lat, round(w.lng::numeric, 3)::float8 AS lng, count(*)::int AS waiting
      FROM area_waitlist w WHERE w.notified_at IS NULL AND w.lat IS NOT NULL
      AND NOT EXISTS (SELECT 1 FROM partner_service_areas a WHERE a.partner_id = $1 AND a.status = 'approved' AND distance_m(a.center_lat, a.center_lng, w.lat, w.lng) <= a.radius_m)
      GROUP BY 1, 2 ORDER BY 3 DESC LIMIT 50`, [who.pid]) : [];

  return {
    partner: { id: p.id, name: p.business_name, code: p.code, rating: Number(p.rating_avg), jarDeposit: Number(p.jar_deposit), acceptingNew: p.accepting_new,
      commissionPct: Number(await setting('commission_pct', 3)), premiumFromFloor: Number(await setting('premium_from_floor', 2)) },
    member: { id: me.id, name: me.full_name, phone: me.phone, code: me.code, role: me.role, route: me.route_name, vehicle: me.vehicle_model, vehicleNo: me.reg_number, onDuty: me.on_duty },
    isOwner: owner, stops, monthBottles: month.n,
    riders: riders.map((r) => ({ id: r.id, name: r.name, initials: initials(r.name), route: r.route || '—', vehicle: r.vehicle || '', assigned: r.assigned, delivered: r.delivered, isYou: r.id === who.mid, onDuty: r.on_duty })),
    wallet: {
      available: Number(wallet.available), processing: Number(wallet.processing), held: Number(wallet.held),
      todayCredited: Number(todayEarn.credited), todayProcessing: Number(todayEarn.processing),
      last7: days.map((d) => ({ date: d.day, amount: Number(d.amount) })),
      withdrawals: payouts.map((x) => ({ amount: Number(x.amount), date: fmtDate(x.requested_at), status: { requested: 'Processing', processing: 'Processing', transferred: 'Transferred', failed: 'Failed', cancelled: 'Cancelled' }[x.status] })),
      bonuses: bonuses.map((b) => ({ amount: Number(b.amount), note: b.note, date: fmtDate(b.created_at) })),
      bank: bank && { name: bank.bank_name, last4: bank.account_last4, holder: bank.holder_name, ifsc: bank.ifsc, verified: bank.verified },
      withdrawMin: Number(await setting('withdraw_min_paise', 50000)),
    },
    requests: requests.map((r) => ({ id: r.id, customer: r.full_name || 'New customer', zone: r.zone,
      address: [r.line1, r.society, r.line2, r.city].filter(Boolean).join(', '), floor: r.floor, hasLift: r.has_lift, tier: r.tier || 'standard',
      kind: r.plan_kind, planJars: r.plan_kind === 'monthly_bill' ? null : r.jars_total, jarsPerDelivery: r.jars_per_delivery, pricePerJar: Number(r.price_per_jar || 0),
      planValue: Number(r.subtotal || 0) - Number(r.supplier_offer || 0), amountHeld: Number(r.total || 0), respondBy: r.respond_by, requestedAt: r.requested_at, landmark: r.landmark })),
    customers: customers.map((c) => ({ id: c.user_id, name: c.full_name || 'Customer', kind: c.plan_kind, status: c.status,
      jarsLeft: c.plan_kind === 'monthly_bill' || !c.plan_kind ? null : c.jars_total - c.jars_used, pricePerJar: Number(c.price_per_jar || 0), autoRenew: c.auto_renew,
      jarsAtHome: c.jars_home, depositPaid: Number(c.deposit_paid), returnRequested: !!c.return_requested_at })),
    invites: invites.map((x) => ({ id: x.id, name: x.name, phone: x.phone.replace('+91', ''), invitedOn: fmtDate(x.created_at) })),
    areas: areas.map((a) => ({ id: a.id, name: a.name, city: a.city || '', lat: a.center_lat, lng: a.center_lng, radiusKm: a.radius_m / 1000,
      priceNormal: Number(a.price_normal), pricePremium: Number(a.price_premium), customers: a.customers })),
    offers: offers.map(offerDto), demand,
    // old pincode-only zones (before map zones) must be redrawn on the map once
    needsZones: !!owner && !areas.some((a) => a.center_lat != null && a.radius_m),
    starting: starting.map((x) => ({ customer: x.full_name, address: x.line1, floor: x.floor, rider: x.rider, firstDelivery: x.first })),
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
    const first = addDays(istToday(), istHour() >= 20 ? 2 : 1);
    await t.query(`UPDATE partner_connections SET status = 'accepted', responded_at = now(), responded_by = $2, rider_member_id = $3, route_id = $4, first_delivery_on = $5 WHERE id = $1`,
      [c.id, who.mid, rider.id, rider.route_id, first]);
    await t.query(`UPDATE orders SET status = 'paid', paid_at = now() WHERE id = $1`, [c.order_id]);
    await t.query(`UPDATE payments SET status = 'captured' WHERE order_id = $1`, [c.order_id]);
    const s = await t.one(`SELECT * FROM subscriptions WHERE order_id = $1`, [c.order_id]);
    const validity = s.plan_kind === 'monthly_bill' ? 3650 : await num('plan_validity_days', 60);
    await t.query(`UPDATE subscriptions SET status = 'active', starts_on = $2, ends_on = $2::date + $3::int WHERE id = $1`, [s.id, first, validity]);
    await t.query(`UPDATE schedules SET route_id = $2, effective_from = $3::date WHERE subscription_id = $1`, [s.id, rider.route_id, first]);
    // jar deposit paid with this order now covers the jars kept at home
    const o = await t.one('SELECT deposit FROM orders WHERE id = $1', [c.order_id]);
    const p = await t.one('SELECT business_name, jar_deposit FROM partners WHERE id = $1', [who.pid]);
    const atHome = s.plan_kind === 'pack' ? 1 : s.jars_per_delivery;
    await t.query(`INSERT INTO jar_holdings(user_id, partner_id, jars, deposit_rate, deposit_paid) VALUES ($1, $2, $3, $4, $5)
      ON CONFLICT (user_id, partner_id) DO UPDATE SET jars = GREATEST(jar_holdings.jars, EXCLUDED.jars),
        deposit_rate = CASE WHEN jar_holdings.jars = 0 THEN EXCLUDED.deposit_rate ELSE jar_holdings.deposit_rate END,
        deposit_paid = jar_holdings.deposit_paid + EXCLUDED.deposit_paid, return_requested_at = NULL, updated_at = now()`,
    [c.user_id, who.pid, atHome, Number(p.jar_deposit), Number(o.deposit)]);
    await notify(t, c.user_id, 'partner', `${p.business_name} accepted!`, s.plan_kind === 'pack' ? 'Tap "Send a jar" whenever you need water.' : `Your first delivery is on ${first}.`);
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
    await notify(t, c.user_id, 'partner', 'Supplier could not accept', 'Your payment hold has been released. Please choose another supplier.');
  });
  return partnerState(who);
});

// Delivered with the customer's code, or left at the door with a photo (if the customer chose that).
route('POST', '/partner/deliveries/:id/deliver', 'partner', async ({ who, params, body }) => {
  await db.tx(async (t) => {
    const d = await t.one(`SELECT d.*, a.leave_at_door FROM deliveries d JOIN addresses a ON a.id = d.address_id WHERE d.id = $1 AND d.partner_id = $2 FOR UPDATE OF d`, [params.id, who.pid]);
    if (!d) throw notFound('Delivery not found');
    if (!['scheduled', 'out_for_delivery'].includes(d.status)) throw bad('already_done', 'This delivery is already marked');
    let proof;
    if (body.code != null && String(body.code) !== '') {
      if (String(body.code) !== handoverCode(d.qr_nonce)) throw bad('wrong_code', 'Code does not match. Ask the customer to check the app.');
      proof = 'code';
    } else if (body.qr) {
      if (String(body.qr) !== `JALLINK:${d.id}:${handoverCode(d.qr_nonce)}`) throw bad('wrong_qr', 'This QR is not for this delivery');
      proof = 'qr';
    } else if (body.photo) {
      if (!d.leave_at_door) throw bad('code_required', 'This customer wants the jar handed over. Ask for their code.');
      const m = /^data:(image\/(?:jpeg|png|webp));base64,([A-Za-z0-9+/=]+)$/.exec(String(body.photo));
      if (!m) throw bad('photo', 'Take a photo of the jar at the door');
      const bytes = Buffer.from(m[2], 'base64');
      if (bytes.length < 200 || bytes.length > 400000) throw bad('photo', 'Photo must be under 400 KB');
      await t.query('INSERT INTO delivery_photos(delivery_id, mime, data) VALUES ($1, $2, $3) ON CONFLICT (delivery_id) DO NOTHING', [d.id, m[1], bytes]);
      proof = 'photo';
    } else throw bad('proof_required', d.leave_at_door ? 'Enter the code or take a photo at the door' : "Enter the customer's 4-digit code");
    const hours = await num('issue_window_hours', 3);
    const h = await t.one('SELECT jars FROM jar_holdings WHERE user_id = $1 AND partner_id = $2', [d.user_id, who.pid]);
    const empties = Math.min(h ? h.jars : 0, d.jars, body.empties != null ? Math.max(0, Number(body.empties)) : d.jars);
    await t.query(`UPDATE deliveries SET status = 'delivered', delivered_at = now(), proof = $2, member_id = COALESCE(member_id, $3), left_at_door = $5,
      issue_window_ends_at = now() + ($4 || ' hours')::interval, empties_collected = $6 WHERE id = $1`, [d.id, proof, who.mid, String(hours), proof === 'photo', empties]);
    const s = d.subscription_id && await t.one('UPDATE subscriptions SET jars_used = LEAST(jars_total, jars_used + $2) WHERE id = $1 RETURNING *', [d.subscription_id, d.jars]);
    // supplier earns the plan's per-jar price minus JalLink's commission
    const perJar = s ? Number(s.supplier_net_per_jar) : 0;
    if (perJar > 0) await t.query(`INSERT INTO partner_ledger(partner_id, entry_type, state, amount, delivery_id, member_id, available_at, note)
      VALUES ($1,'earning','processing',$2,$3,$4, now() + ($5 || ' hours')::interval, $6)`,
    [who.pid, Math.round(perJar * d.jars), d.id, who.mid, String(hours), `Delivery · ${d.jars} jar(s)`]);
    if (s && s.plan_kind !== 'monthly_bill' && s.jars_used >= s.jars_total) {
      await t.query(`UPDATE subscriptions SET status = 'completed' WHERE id = $1`, [s.id]);
      await activateQueued(t, s);
    }
    // the friend's first delivery earns the referrer their reward
    const firstEver = await t.one(`SELECT count(*)::int AS n FROM deliveries WHERE user_id = $1 AND status IN ('delivered','completed','issue')`, [d.user_id]);
    if (firstEver.n === 1) {
      const ref = await t.one(`SELECT * FROM referrals WHERE friend_user_id = $1 AND status = 'joined' FOR UPDATE`, [d.user_id]);
      if (ref) {
        const limit = await num('referral_monthly_limit', 10);
        const done = await t.one(`SELECT count(*)::int AS n FROM referrals WHERE referrer_user_id = $1 AND status = 'rewarded' AND rewarded_at > date_trunc('month', now())`, [ref.referrer_user_id]);
        if (done.n >= limit) await t.query(`UPDATE referrals SET status = 'blocked', block_reason = 'monthly_limit' WHERE id = $1`, [ref.id]);
        else {
          const amt = await num('referral_reward_paise', 10000);
          const friend = await t.one('SELECT full_name FROM users WHERE id = $1', [d.user_id]);
          await t.query(`UPDATE referrals SET status = 'rewarded', rewarded_at = now() WHERE id = $1`, [ref.id]);
          await t.query(`INSERT INTO credit_ledger(user_id, entry_type, state, amount, available_at, expires_at, note) VALUES ($1,'earned','available',$2, now(), now() + ($3 || ' days')::interval, $4)`,
            [ref.referrer_user_id, amt, String(await num('credit_expiry_days', 180)), `Referral: ${friend.full_name || 'a friend'}`]);
          await notify(t, ref.referrer_user_id, 'referral', `You earned ₹${amt / 100} credit`, `${friend.full_name || 'Your friend'} got their first jar. The credit comes off your next plan.`);
        }
      }
    }
    await notify(t, d.user_id, 'delivery', proof === 'photo' ? 'Left at your door' : 'Delivered',
      `${d.jars} jar(s) ${proof === 'photo' ? 'left at your door; see the photo in History' : 'delivered'}. Report a problem within ${hours} hours if anything is wrong.`);
    if (s) await scheduleRenewal(t, s.id);
  });
  return partnerState(who);
});

route('POST', '/partner/withdraw', 'partner', async ({ who, body }) => {
  const amount = Math.round(Number(body.amount));
  await db.tx(async (t) => {
    const w = await t.one('SELECT available FROM v_partner_wallet WHERE partner_id = $1', [who.pid]);
    const min = await num('withdraw_min_paise', 50000);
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

// Delete a supplier or rider account (Play Store requirement).
route('POST', '/partner/delete', 'partner', async ({ who, body }) => {
  if (body.confirm !== 'DELETE') throw bad('confirm', 'Type DELETE to confirm');
  await db.tx(async (t) => {
    const me = await t.one('SELECT role FROM partner_members WHERE id = $1', [who.mid]);
    if (me.role === 'owner') {
      const live = await t.one(`SELECT count(*)::int AS n FROM subscriptions WHERE partner_id = $1 AND status IN ('active','paused','queued','pending_payment')`, [who.pid]);
      if (live.n > 0) throw bad('active_customers', `You still have ${live.n} customer plan(s). Finish or refund them before deleting your account.`);
      const w = await t.one('SELECT available, processing FROM v_partner_wallet WHERE partner_id = $1', [who.pid]);
      if (Number(w.available) + Number(w.processing) > 0) throw bad('balance', 'Withdraw your balance before deleting your account');
      await t.query(`UPDATE partners SET status = 'suspended', accepting_new = false WHERE id = $1`, [who.pid]);
      await t.query(`UPDATE partner_service_areas SET status = 'paused' WHERE partner_id = $1`, [who.pid]);
      await t.query(`UPDATE partner_members SET is_active = false, left_at = now() WHERE partner_id = $1`, [who.pid]);
    } else await t.query(`UPDATE partner_members SET is_active = false, left_at = now() WHERE id = $1`, [who.mid]);
    await deleteUser(t, who.uid);
  });
  return { deleted: true };
});

// ================================================================= DEMO ONLY: move the clock for AutoPay tests
route('POST', '/dev/tick', null, async ({ body }) => {
  if (process.env.ALLOW_DEV_TICK !== '1') throw notFound('No such endpoint');
  await runAutopay(Date.now() + Math.max(0, Number(body.hours) || 0) * 3600e3, { closeCurrentMonth: !!body.closeMonth });
  return { ok: true };
});

// ================================================================= PUBLIC PAGES (Play Store listing links)
const page = (title, html) => ({ __html: `<!DOCTYPE html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>${title} · JalLink</title>
<style>body{font:16px/1.6 system-ui,sans-serif;max-width:720px;margin:0 auto;padding:24px;color:#14213d}h1{font-size:28px}h2{font-size:19px;margin-top:28px}input,button{font:inherit;padding:10px 12px;border-radius:8px;border:1px solid #b8c4d6;margin:4px 0}button{background:#0a4bb5;color:#fff;border:0;cursor:pointer}.muted{color:#56677d}#msg{margin-top:12px;font-weight:600}</style></head><body>${html}</body></html>` });

route('GET', '/privacy', null, async () => page('Privacy policy', `<h1>JalLink privacy policy</h1><p class="muted">Last updated 19 December 2026</p>
<p>JalLink connects customers with local water-jar suppliers. This page explains what we collect and why.</p>
<h2>What we collect</h2><ul><li><b>Phone number</b>, to log you in with a one-time code.</li><li><b>Name and delivery address</b>, including the map pin you place, floor, lift and landmark, so the supplier can deliver.</li>
<li><b>Location</b>, only when you tap “Use my location” while placing your pin. We never track location in the background. To fill in your area, city and pincode, the pin’s position is sent from our server to a map service (OpenStreetMap, or Google Maps if enabled); no name or phone number is sent with it.</li>
<li><b>Orders, deliveries and payments</b>: plan, jars, amounts, refunds. Card and UPI details are handled by our payment partner, not stored by JalLink.</li>
<li><b>Delivery photos</b>, only if you choose “Leave at door”.</li><li><b>For suppliers and riders</b>: business name, zones, prices, bank details for payouts, and delivery records.</li></ul>
<h2>Who sees it</h2><p>Your supplier and their rider see your name, address and delivery notes for the deliveries they make. We do not sell your data or use it for advertising.</p>
<h2>How long we keep it</h2><p>While your account is open. After you delete your account we remove your name, phone, address and photos; we keep order and payment records as tax law requires.</p>
<h2>Your choices</h2><p>You can edit your details in the app, and delete your account in the app (Account → Delete account) or on <a href="/delete-account">this page</a>.</p>
<h2>Contact</h2><p>Questions: write to the JalLink team through the app’s Help screen.</p>`));

route('GET', '/terms', null, async () => page('Terms of use', `<h1>JalLink terms of use</h1><p class="muted">Last updated 19 December 2026</p>
<p>JalLink is a marketplace: independent suppliers sell and deliver water jars; JalLink provides the app and handles payments.</p>
<h2>Plans and prices</h2><ul><li>Each supplier sets a price per 20 L jar for each delivery zone, and a higher price for upper floors without a lift.</li>
<li>The price is locked when you buy a plan. Price changes apply to your next plan.</li><li>JalLink adds a small fee per plan, shown before you pay.</li>
<li>A prepaid plan is counted in jars and stays valid for the days shown at checkout; pausing extends it.</li></ul>
<h2>Discounts and referrals</h2><ul><li>One JalLink discount per plan (coupon, welcome offer or credit), shown at checkout.</li>
<li>Referral credit is a discount on future plans. It cannot be withdrawn, sent to anyone or exchanged for cash, and it expires.</li>
<li>Rewards are never given for ratings or reviews.</li></ul>
<h2>AutoPay</h2><p>If you switch on AutoPay you approve a maximum amount per charge. You get a notice at least 24 hours before each charge with the exact amount. You can switch it off any time.</p>
<h2>Cancelling and refunds</h2><p>Cancel any time: unused jars are refunded at the price you paid, any credit you used comes back as credit, and the jar deposit is refunded when the supplier collects the jars.</p>`));

route('GET', '/delete-account', null, async () => page('Delete your account', `<h1>Delete your JalLink account</h1>
<p>You can also do this in the app: <b>Account → Delete account</b>.</p>
<p>Deleting removes your name, phone number, addresses and delivery photos. Unused jars in a plan are refunded, credit is forfeited, and AutoPay stops. Order and payment records are kept as tax law requires.</p>
<div id="s1"><input id="ph" placeholder="10-digit mobile number" inputmode="numeric"> <button onclick="otp()">Send code</button></div>
<div id="s2" hidden><input id="code" placeholder="Code" inputmode="numeric"> <label><input type="checkbox" id="ok"> I understand this cannot be undone</label><br><button onclick="del()">Delete my account</button></div>
<div id="msg"></div>
<script>
let phone='';const m=document.getElementById('msg');
async function call(p,b,t){const r=await fetch(p,{method:'POST',headers:{'content-type':'application/json',...(t?{authorization:'Bearer '+t}:{})},body:JSON.stringify(b)});const j=await r.json();if(!r.ok)throw new Error(j.message||'Something went wrong');return j}
async function otp(){try{phone=document.getElementById('ph').value;await call('/auth/otp',{phone});document.getElementById('s2').hidden=false;m.textContent='Code sent.'}catch(e){m.textContent=e.message}}
async function del(){if(!document.getElementById('ok').checked){m.textContent='Tick the box to confirm.';return}
try{const v=await call('/auth/verify',{phone,code:document.getElementById('code').value,role:'customer'});const r=await call('/me/delete',{confirm:'DELETE'},v.token);m.textContent='Your account is deleted.'+(r.refunded?' Refund: ₹'+(r.refunded/100)+'.':'')}catch(e){m.textContent=e.message}}
</script>`));

// ---------------------------------------------------------------- start
server.listen(PORT, () => console.log(`JalLink API listening on :${PORT}`));
process.on('SIGTERM', () => { server.close(); db.end(); process.exit(0); });
