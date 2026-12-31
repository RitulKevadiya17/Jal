'use strict';
// 31 Dec 2026 screens: Invite and free bottles, Autopay, language, phone change, help tickets, GST
// bill, ads, live bulk orders, Business Contact; partner Today/Tomorrow, wallet summary, documents,
// records and notices, stage choice, live offers; uploads.
const crypto = require('crypto');
const L = require('../lib');
const R = require('../rules');
const ops = require('../ops');
const pay = require('../services/payments');
const { bad, notFound, conflict, forbidden } = L;

const ALPH = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
const DOC_KINDS = ['vehicle', 'rc', 'licence', 'aadhaar', 'pan', 'gst', 'light_bill'];
const DOC_NAMES = { vehicle: 'Vehicle photo', rc: 'Vehicle RC', licence: 'Driving licence', aadhaar: 'Aadhaar card', pan: 'PAN card', gst: 'GST certificate', light_bill: 'Light bill (address proof)' };
const TICKET_CATS = ['Delivery', 'Payment', 'Plan', 'Partner', 'Address', 'App', 'Other'];

module.exports = ({ db, route, core }) => {
  const S = () => core.settings();
  const otp = require('../services/otp')(db);
  const text = (v, max) => (v == null ? null : String(v).replace(/\s+/g, ' ').trim().slice(0, max) || null);
  const mask = core.maskName;

  // ================================================================ uploads
  // Photos and PDFs live in the database (base64 in, max ~2.5 MB). Documents are private: the owner
  // and JalLink admins can open them. Business photos and banners are public.
  route('POST', '/files', 'user', async ({ user, body }) => fileIn(user.id, body));
  route('POST', '/admin/files', 'admin:settings', async ({ body }) => fileIn(null, { ...body, purpose: 'banner' }));
  async function fileIn(ownerId, body) {
    const purpose = ['document', 'business', 'banner', 'partner_photo'].includes(body.purpose) ? body.purpose : null;
    if (!purpose) throw bad('purpose');
    const mime = String(body.mime || '');
    const ok = purpose === 'document' ? ['image/jpeg', 'image/png', 'image/webp', 'application/pdf'] : purpose === 'banner' ? ['image/jpeg', 'image/png', 'image/webp', 'video/mp4'] : ['image/jpeg', 'image/png', 'image/webp'];
    if (!ok.includes(mime)) throw bad('mime', 'Choose a photo (JPG or PNG)' + (purpose === 'document' ? ' or a PDF.' : '.'));
    const buf = Buffer.from(String(body.data || ''), 'base64');
    if (buf.length < 100) throw bad('data', 'The file is empty.');
    if (buf.length > 2.6e6) throw bad('too_large', 'The file is too big. Use a photo under 2.5 MB.');
    // The bytes must match the type.
    const magic = { 'image/jpeg': [0xff, 0xd8], 'image/png': [0x89, 0x50], 'application/pdf': [0x25, 0x50], 'image/webp': [0x52, 0x49] }[mime];
    if (magic && (buf[0] !== magic[0] || buf[1] !== magic[1])) throw bad('mime', 'This file is not a real ' + mime.split('/')[1].toUpperCase() + '.');
    const f = await db.one(`INSERT INTO files(owner_id, purpose, mime, size, data, public) VALUES ($1,$2,$3,$4,$5,$6) RETURNING id`, [ownerId, purpose, mime, buf.length, buf, purpose !== 'document']);
    return { id: f.id, url: `/files/${f.id}` };
  }
  route('GET', '/files/:id', 'public', async ({ who, params }) => {
    const f = await db.one('SELECT * FROM files WHERE id = $1', [params.id]);
    if (!f) throw notFound();
    if (!f.public) {
      if (!who) throw new L.HttpError(401, 'unauthorized', 'Please log in again');
      if (!(who.aid || (who.uid && who.uid === f.owner_id))) throw forbidden();
    }
    return { __raw: { type: f.mime, body: f.data, cache: f.public ? 'public, max-age=86400' : 'private, no-store' } };
  });

  // ================================================================ customer: invite and free bottles
  async function refCode(t, uid) {
    const c = await t.one('SELECT ref_code FROM customers WHERE user_id = $1', [uid]);
    if (c && c.ref_code) return c.ref_code;
    for (let i = 0; i < 20; i++) {
      const code = 'JL-' + Array.from({ length: 4 }, () => ALPH[crypto.randomInt(ALPH.length)]).join('');
      const r = await t.one(`UPDATE customers SET ref_code = $2 WHERE user_id = $1 AND ref_code IS NULL AND NOT EXISTS (SELECT 1 FROM customers WHERE ref_code = $2) RETURNING ref_code`, [uid, code]);
      if (r) return r.ref_code;
      const again = await t.one('SELECT ref_code FROM customers WHERE user_id = $1', [uid]);
      if (again && again.ref_code) return again.ref_code;
    }
    throw new L.HttpError(500, 'code', 'Could not make a code. Try again.');
  }
  route('GET', '/invite', 'customer', async ({ user, customer }) => {
    const s = await S();
    const code = await refCode(db, user.id);
    const friends = await db.many(`SELECT u.name, c.referred_at, (SELECT count(*)::int FROM free_bottles f WHERE f.customer_id = $1 AND f.friend_id = u.id AND f.kind = 'referral') AS earned,
        EXISTS (SELECT 1 FROM plans p WHERE p.customer_id = u.id AND p.status = 'active') AS active
      FROM customers c JOIN users u ON u.id = c.user_id WHERE c.referred_by = $1 AND u.status = 'active' ORDER BY c.referred_at DESC`, [user.id]);
    const by = customer.referred_by ? await db.one('SELECT name FROM users WHERE id = $1', [customer.referred_by]) : null;
    return {
      code, link: `https://jallink.com/i/${code}`, max: s.customer_ref_max, count: friends.length, freeBottles: await core.freeBalance(db, user.id),
      earnedTotal: friends.reduce((a, f) => a + f.earned, 0), freeValue: s.free_bottle_value_paise,
      friends: friends.map((f) => ({ name: mask(f.name), joined: f.referred_at, earned: f.earned, active: f.active })),
      joinedWith: by ? { name: mask(by.name) } : null, canEnterCode: !customer.referred_by,
      share: `Join me on JalLink for 20 L water jars at home. Use my code ${code} when you sign up: https://jallink.com/i/${code}`,
    };
  });
  route('POST', '/invite/code', 'customer', async ({ user, customer, body }) => db.tx(async (t) => {
    const s = await S();
    if (customer.referred_by) throw conflict('done', 'You already joined with a friend’s code.');
    const code = String(body.code || '').toUpperCase().replace(/\s/g, '').replace(/^JL-?/, 'JL-');
    if (!/^JL-[A-Z0-9]{4}$/.test(code)) throw bad('code', 'Enter the code like JL-AB12.');
    const owner = await t.one(`SELECT c.user_id, c.referred_by FROM customers c JOIN users u ON u.id = c.user_id WHERE c.ref_code = $1 AND u.status = 'active' FOR UPDATE OF c`, [code]);
    if (!owner) throw bad('code', 'No one has this code. Check it with your friend.');
    if (owner.user_id === user.id) throw bad('code', 'This is your own code. Enter your friend’s code.');
    if (owner.referred_by === user.id) throw bad('code', 'You invited this friend, so you can’t use their code.');
    const n = await t.one('SELECT count(*)::int AS n FROM customers WHERE referred_by = $1', [owner.user_id]);
    if (n.n >= s.customer_ref_max) throw conflict('full', 'Your friend has already invited the most people allowed.');
    await t.query('UPDATE customers SET referred_by = $2, referred_at = now() WHERE user_id = $1 AND referred_by IS NULL', [user.id, owner.user_id]);
    await core.notify(t, owner.user_id, 'friend_joined', 'A friend used your code', `${mask(user.name)} joined with your code. You get 1 free bottle each time they renew.`, {});
    return { ok: true };
  }));
  route('GET', '/free-bottles', 'customer', async ({ user }) => {
    const s = await S();
    const rows = await db.many(`SELECT f.delta, f.kind, f.note, f.created_at, u.name AS friend FROM free_bottles f LEFT JOIN users u ON u.id = f.friend_id WHERE f.customer_id = $1 ORDER BY f.created_at DESC LIMIT 100`, [user.id]);
    return { balance: await core.freeBalance(db, user.id), value: s.free_bottle_value_paise,
      items: rows.map((r) => ({ delta: r.delta, kind: r.kind, note: r.kind === 'referral' ? `${mask(r.friend)} renewed` : r.note, at: r.created_at })) };
  });

  // ================================================================ customer: settings
  route('PUT', '/me/autopay', 'customer', async ({ user, customer, body }) => {
    const on = body.on != null ? !!body.on : customer.autopay_on, useFree = body.useFree != null ? !!body.useFree : customer.autopay_free;
    await db.query('UPDATE customers SET autopay_on = $2, autopay_free = $3 WHERE user_id = $1', [user.id, on, useFree]);
    return { on, useFree, note: pay.live() ? 'You get a notice 2 days before; tap Pay to renew.' : 'Test mode: renewal still needs one tap.' };
  });
  route('PUT', '/me/lang', 'user', async ({ user, body }) => {
    const lang = ['gu', 'hi', 'en'].includes(body.lang) ? body.lang : null;
    if (!lang) throw bad('lang');
    await db.query('UPDATE users SET lang = $2 WHERE id = $1', [user.id, lang]);
    return { lang };
  });
  // New phone number: a code goes to the NEW number; the old one stays until it is verified.
  route('POST', '/me/phone/otp', 'user', async ({ user, body }) => {
    const phone = L.normPhone(body.phone);
    if (!phone) throw bad('phone', 'Enter a 10-digit mobile number.');
    if (phone === user.phone) throw bad('phone', 'This is your number already.');
    if (await db.one(`SELECT 1 FROM users WHERE phone = $1 AND status <> 'deleted'`, [phone])) throw conflict('taken', 'This number already has a JalLink account.');
    return otp.issue(phone, 'phone_change:' + user.id);
  });
  route('POST', '/me/phone/verify', 'user', async ({ user, body }) => {
    const phone = L.normPhone(body.phone);
    if (!phone) throw bad('phone');
    await otp.check(phone, body.code, 'phone_change:' + user.id);
    if (await db.one(`SELECT 1 FROM users WHERE phone = $1 AND status <> 'deleted'`, [phone])) throw conflict('taken', 'This number already has a JalLink account.');
    await db.query('UPDATE users SET phone = $2 WHERE id = $1', [user.id, phone]);
    return { ok: true, phone };
  });

  // ================================================================ help tickets
  route('GET', '/support/tickets', 'user', async ({ user }) => ({
    categories: TICKET_CATS,
    items: await db.many(`SELECT s.id, s.code, s.category, s.message, s.status, s.created_at, (SELECT count(*)::int FROM support_replies r WHERE r.request_id = s.id AND r.from_admin) AS replies
      FROM support_requests s WHERE s.user_id = $1 ORDER BY s.created_at DESC LIMIT 50`, [user.id]),
  }));
  route('POST', '/support/tickets', 'user', async ({ user, body }) => {
    const cat = TICKET_CATS.includes(body.category) ? body.category : 'Other';
    const msg = text(body.message, 1000);
    if (!msg || msg.length < 5) throw bad('message', 'Tell us a little more.');
    const n = await db.one(`SELECT nextval('ticket_seq')::int AS n`);
    const kind = cat === 'Partner' ? 'report_partner' : cat === 'Address' ? 'move_address' : 'other';
    const r = await db.one(`INSERT INTO support_requests(user_id, kind, message, category, code) VALUES ($1,$2,$3,$4,$5) RETURNING id, code`, [user.id, kind, msg, cat, 'JL-' + n.n]);
    return { id: r.id, code: r.code };
  });
  route('GET', '/support/tickets/:id', 'user', async ({ user, params }) => {
    const s = await db.one('SELECT id, code, category, message, status, created_at, closed_at FROM support_requests WHERE id = $1 AND user_id = $2', [params.id, user.id]);
    if (!s) throw notFound();
    return { ...s, replies: await db.many('SELECT from_admin, body, created_at FROM support_replies WHERE request_id = $1 ORDER BY id', [s.id]) };
  });
  route('POST', '/support/tickets/:id/reply', 'user', async ({ user, params, body }) => {
    const s = await db.one(`SELECT id FROM support_requests WHERE id = $1 AND user_id = $2`, [params.id, user.id]);
    if (!s) throw notFound();
    const msg = text(body.message, 1000);
    if (!msg) throw bad('message');
    await db.query(`INSERT INTO support_replies(request_id, from_admin, body) VALUES ($1, false, $2)`, [s.id, msg]);
    await db.query(`UPDATE support_requests SET status = 'open', closed_at = NULL WHERE id = $1`, [s.id]);
    return { ok: true };
  });

  // ================================================================ GST bill
  // The app opens a signed link; the page can be saved as PDF or printed from the browser.
  const billSig = (id) => crypto.createHmac('sha256', process.env.JWT_SECRET || 'dev-secret-change-me').update('bill:' + id).digest('hex').slice(0, 24);
  route('GET', '/payments/:id/bill', 'customer', async ({ user, params }) => {
    const p = await db.one(`SELECT id FROM payments WHERE id = $1 AND customer_id = $2 AND status = 'captured'`, [params.id, user.id]);
    if (!p) throw notFound('The bill is ready once the payment is taken.');
    return { url: `/bill/${p.id}/${billSig(p.id)}` };
  });
  route('GET', '/bill/:id/:sig', 'public', async ({ params }) => {
    if (params.sig.length !== 24 || !crypto.timingSafeEqual(Buffer.from(params.sig), Buffer.from(billSig(params.id)))) throw notFound();
    const s = await S();
    const p = await db.one(`SELECT pay.*, u.name, u.phone, c.flat, c.society, c.area, c.city, c.pincode, pl.bottles AS pbottles, pl.price AS pprice, b.bottles AS bbottles, b.price AS bprice,
        pr.business_name FROM payments pay JOIN users u ON u.id = pay.customer_id LEFT JOIN customers c ON c.user_id = pay.customer_id
        LEFT JOIN plans pl ON pl.id = pay.plan_id LEFT JOIN bulk_orders b ON b.id = pay.bulk_id LEFT JOIN partners pr ON pr.id = COALESCE(pl.partner_id, b.partner_id) WHERE pay.id = $1`, [params.id]);
    if (!p) throw notFound();
    const esc = (x) => String(x ?? '').replace(/[&<>"]/g, (ch) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[ch]));
    const bottles = p.pbottles || p.bbottles, price = p.pprice || p.bprice;
    const gst = Math.round(p.fee - p.fee / 1.18), feeNet = p.fee - gst;
    const free = p.free_used || 0, freeAmt = Math.max(0, p.base + p.fee - p.amount);
    const row = (a, b) => `<tr><td>${a}</td><td class="r">${b}</td></tr>`;
    const html = `<!DOCTYPE html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>JalLink bill ${esc(p.id.slice(0, 8).toUpperCase())}</title>
<style>body{font:15px/1.5 system-ui,sans-serif;color:#10233F;max-width:640px;margin:24px auto;padding:0 16px}h1{color:#003580;font-size:22px;margin:0}table{width:100%;border-collapse:collapse;margin:16px 0}td{padding:8px 0;border-bottom:1px solid #DCE5EF}.r{text-align:right}.t td{font-weight:700;border-top:2px solid #003580}.m{color:#55657A;font-size:13px}button{background:#147A20;color:#fff;border:0;border-radius:8px;padding:12px 18px;font-size:15px}@media print{button{display:none}}</style></head><body>
<h1>JalLink</h1><div class="m">${esc(s.company_name || 'JalLink')} · ${esc(s.company_address || 'Surat, Gujarat')}${s.gstin ? ' · GSTIN ' + esc(s.gstin) : ''}</div>
<p><b>Tax invoice</b><br>Bill no. ${esc(p.id.slice(0, 8).toUpperCase())} · ${esc(L.fmtDate(L.dstr(p.captured_at || p.created_at)))}</p>
<p>${esc(p.name || '')} · +91 ${esc(String(p.phone).slice(-10))}<br><span class="m">${esc([p.flat, p.society, p.area, p.city, p.pincode].filter(Boolean).join(', '))}</span></p>
<table>${row(`Water: ${bottles} bottles × ${esc(L.rupee(price))} (${esc(p.business_name || 'partner')})`, esc(L.rupee(p.base)))}
${free ? row(`Free bottles: ${free} × ${esc(L.rupee(s.free_bottle_value_paise))}`, '− ' + esc(L.rupee(freeAmt))) : ''}
${row('Platform fee', esc(L.rupee(feeNet)))}${row('GST 18% on platform fee', esc(L.rupee(gst)))}
<tr class="t"><td>Total paid</td><td class="r">${esc(L.rupee(p.amount))}</td></tr></table>
<p class="m">Water is supplied by the partner named above. GST applies to the JalLink platform fee only.</p>
<button onclick="print()">Save as PDF / Print</button></body></html>`;
    return { __raw: { type: 'text/html; charset=utf-8', body: html, cache: 'private, no-store' } };
  });

  // ================================================================ ads and info banners
  route('GET', '/banners', 'user', async ({ query }) => {
    const place = query.place === 'biz_info' ? 'biz_info' : 'home_ad';
    return { items: await db.many(`SELECT id, title, subtitle, image, link FROM banners WHERE place = $1 AND active AND (starts_on IS NULL OR starts_on <= $2) AND (ends_on IS NULL OR ends_on >= $2) ORDER BY sort, created_at`, [place, L.today()]) };
  });
  route('POST', '/banners/:id/click', 'user', async ({ params }) => { await db.query('UPDATE banners SET clicks = clicks + 1 WHERE id = $1', [params.id]); return { ok: true }; });

  // ================================================================ customer: live bulk order
  route('POST', '/bulk/live', 'customer', async ({ user, customer, body }) => db.tx(async (t) => {
    const s = await S();
    const bottles = Math.floor(Number(body.bottles));
    if (!(bottles >= 1 && bottles <= 100)) throw bad('bottles', 'Choose 1 to 100 bottles.');
    let lat = customer.lat, lng = customer.lng, address = [customer.flat, customer.society, customer.road, customer.area].filter(Boolean).join(', ');
    if (body.where === 'live') {
      lat = Number(body.lat); lng = Number(body.lng);
      if (!(Math.abs(lat) <= 90 && Math.abs(lng) <= 180) || (lat === 0 && lng === 0)) throw bad('pin', 'Turn on location to use where you are now.');
      address = text(body.address, 200) || 'Live location';
    }
    if (lat == null) throw bad('address', 'Add your address first.');
    if (await t.one(`SELECT 1 FROM bulk_orders WHERE customer_id = $1 AND live AND status IN ('requested','broadcast')`, [user.id])) throw conflict('open', 'You already have a live order waiting.');
    const plan = await t.one(`SELECT * FROM plans WHERE customer_id = $1 AND status = 'active' AND start_date < '2999-01-01' ORDER BY start_date LIMIT 1`, [user.id]);
    const own = plan ? plan.partner_id : null;
    const matches = await core.matchPartners(t, { ...customer, lat, lng });
    const m = (own && matches.find((x) => x.partnerId === own)) || matches[0];
    const price = plan && plan.partner_id === (m && m.partnerId) ? plan.price : m ? m.price : null;
    if (!price) throw conflict('not_served', 'No JalLink partner delivers here yet.');
    const freeAvail = await core.freeBalance(t, user.id);
    const free = body.useFree ? Math.min(freeAvail, bottles) : 0;
    const b = R.bill({ bottles, price, fee: s.bulk_fee_paise, free, freeValue: s.free_bottle_value_paise });
    if (body.quote) return { bill: b, price, freeAvailable: freeAvail, ownPartner: own ? (await t.one('SELECT business_name FROM partners WHERE id = $1', [own])).business_name : null, ownMinutes: s.live_own_minutes, radiusKm: s.live_radius_km };
    const bulk = await t.one(`INSERT INTO bulk_orders(customer_id, partner_id, area_id, bottles, date, slot, price, status, live, lat, lng, address, free_used)
      VALUES ($1,$2,$3,$4,$5,'now',$6,'requested',true,$7,$8,$9,$10) RETURNING id`,
      [user.id, own && m && m.partnerId === own ? own : null, m ? m.areaId : null, bottles, L.today(), price, lat, lng, address, b.free]);
    const p = await t.one(`INSERT INTO payments(customer_id, bulk_id, base, extra, fee, credit_used, amount, status, free_used) VALUES ($1,$2,$3,0,$4,0,$5,'created',$6) RETURNING *`,
      [user.id, bulk.id, b.base, b.fee, b.amount, b.free]);
    const o = await pay.createOrder(p.id, p.amount);
    await t.query('UPDATE payments SET gateway = $2, gateway_order = $3 WHERE id = $1', [p.id, o.gateway, o.order]);
    return { bulkId: bulk.id, bill: b, payment: { id: p.id, amount: p.amount, gateway: o.gateway, order: o.order, keyId: o.keyId || null } };
  }));
  route('GET', '/bulk/live/:id', 'customer', async ({ user, params }) => {
    const b = await db.one(`SELECT b.*, p.business_name, u.phone, p.last_lat, p.last_lng, p.last_at FROM bulk_orders b LEFT JOIN partners p ON p.id = b.partner_id LEFT JOIN users u ON u.id = p.owner_id WHERE b.id = $1 AND b.customer_id = $2`, [params.id, user.id]);
    if (!b) throw notFound();
    const d = await db.one('SELECT status, delivered_at FROM deliveries WHERE bulk_id = $1', [b.id]);
    const fresh = b.last_at && (L.clock.now() - new Date(b.last_at)) < 5 * 60e3;
    const dist = fresh && b.lat != null ? L.distanceM(b.last_lat, b.last_lng, b.lat, b.lng) : null;
    const offers = await db.one(`SELECT count(*)::int AS n FROM bulk_offers WHERE bulk_id = $1`, [b.id]);
    return { id: b.id, status: d && d.status === 'delivered' ? 'delivered' : b.status, bottles: b.bottles, address: b.address, lat: b.lat, lng: b.lng,
      stage: b.status === 'requested' && b.own_until ? 'own' : b.status === 'broadcast' ? 'nearby' : null, ownUntil: b.own_until, offers: offers.n,
      partner: b.status === 'accepted' || b.status === 'delivered' ? { name: b.business_name, phone: b.phone, lat: fresh ? b.last_lat : null, lng: fresh ? b.last_lng : null } : null,
      distanceM: dist != null ? Math.round(dist) : null, etaMin: dist != null ? Math.max(2, Math.round(dist / 1000 / 18 * 60)) : null,
      code: b.status === 'accepted' ? b.code : null, deliveredAt: d && d.delivered_at };
  });
  route('POST', '/bulk/live/:id/cancel', 'customer', async ({ user, params }) => db.tx(async (t) => {
    const b = await t.one(`SELECT * FROM bulk_orders WHERE id = $1 AND customer_id = $2 AND live FOR UPDATE`, [params.id, user.id]);
    if (!b) throw notFound();
    if (!['requested', 'broadcast'].includes(b.status)) throw conflict('taken', 'A partner already accepted. Call them to change it.');
    await t.query(`UPDATE bulk_orders SET status = 'cancelled' WHERE id = $1`, [b.id]);
    await t.query(`UPDATE bulk_offers SET status = 'gone' WHERE bulk_id = $1 AND status = 'open'`, [b.id]);
    const p = await t.one('SELECT * FROM payments WHERE bulk_id = $1', [b.id]);
    if (p && p.status === 'held') await core.releasePayment(t, p, 'Live order cancelled');
    return { ok: true };
  }));

  // ================================================================ Business Contact
  const openNow = (hours) => {
    if (!hours || typeof hours !== 'object') return null;
    const { hour, minute } = L.istParts();
    const dow = String(((new Date(L.clock.now().getTime() + 5.5 * 3600e3).getUTCDay() + 6) % 7) + 1); // 1 = Monday
    const h = hours[dow];
    if (h === undefined) return null;
    if (!h) return false;
    const now = hour * 60 + minute, [a, b] = h.map((x) => { const [hh, mm] = String(x).split(':').map(Number); return hh * 60 + (mm || 0); });
    return b > a ? now >= a && now < b : now >= a || now < b;
  };
  const listingDto = (l, lat, lng) => ({ id: l.id, name: l.name, category: l.category, area: l.area, city: l.city, address: l.address, lat: l.lat, lng: l.lng,
    phone: l.phone, whatsapp: l.whatsapp, hours: l.hours, photo: l.photo ? `/files/${l.photo}` : null, rating: l.rating != null ? Math.round(Number(l.rating) * 10) / 10 : null, ratings: l.ratings || 0,
    open: l.closed_until && L.dstr(l.closed_until) >= L.today() ? false : openNow(l.hours), distanceKm: lat != null && Number.isFinite(lat) ? Math.round(L.distanceM(lat, lng, l.lat, l.lng) / 100) / 10 : null,
    status: l.status, reason: l.reason, mine: undefined });
  const LISTING_SQL = `SELECT l.*, (SELECT AVG(stars) FROM biz_ratings r WHERE r.listing_id = l.id AND NOT r.hidden) AS rating, (SELECT count(*)::int FROM biz_ratings r WHERE r.listing_id = l.id AND NOT r.hidden) AS ratings FROM biz_listings l`;

  route('GET', '/biz/home', 'user', async ({ user }) => {
    const s = await S();
    const c = await db.one('SELECT biz_intro_seen, city, area FROM customers WHERE user_id = $1', [user.id]);
    return {
      on: s.switch_directory !== false, video: s.biz_intro_video || null, showIntro: !!s.biz_intro_video && !(c && c.biz_intro_seen),
      banners: await db.many(`SELECT id, title, subtitle, image, link FROM banners WHERE place = 'biz_info' AND active AND (starts_on IS NULL OR starts_on <= $1) AND (ends_on IS NULL OR ends_on >= $1) ORDER BY sort`, [L.today()]),
      categories: await db.many(`SELECT k.code, k.name, k.icon, k.color, (SELECT count(*)::int FROM biz_listings l WHERE l.category = k.code AND l.status = 'approved') AS n FROM biz_categories k WHERE k.active ORDER BY k.sort`),
      cities: (await db.many(`SELECT DISTINCT city FROM biz_listings WHERE status = 'approved' ORDER BY city`)).map((r) => r.city),
      areas: (await db.many(`SELECT area, count(*)::int AS n FROM biz_listings WHERE status = 'approved' GROUP BY area ORDER BY area`)),
      myCity: (c && c.city) || s.city, myArea: c && c.area,
    };
  });
  route('POST', '/biz/intro-seen', 'customer', async ({ user }) => { await db.query('UPDATE customers SET biz_intro_seen = true WHERE user_id = $1', [user.id]); return { ok: true }; });
  route('GET', '/biz', 'user', async ({ query }) => {
    const s = await S();
    const lat = query.lat != null ? Number(query.lat) : null, lng = query.lng != null ? Number(query.lng) : null;
    const q = text(query.q, 60);
    const rows = await db.many(`${LISTING_SQL} WHERE l.status = 'approved' AND ($1::text IS NULL OR l.category = $1) AND ($2::text IS NULL OR lower(l.area) = lower($2))
        AND ($3::text IS NULL OR lower(l.city) = lower($3)) AND ($4::text IS NULL OR l.name ILIKE '%' || $4 || '%' OR l.area ILIKE '%' || $4 || '%' OR l.category ILIKE '%' || $4 || '%')
      ORDER BY l.name LIMIT 300`, [text(query.category, 30), text(query.area, 60), text(query.city, 60), q]);
    let items = rows.map((l) => listingDto(l, lat, lng));
    if (lat != null && Number.isFinite(lat)) {
      if (query.near) items = items.filter((x) => x.distanceKm != null && x.distanceKm <= s.biz_radius_km);
      items.sort((a, b) => (a.distanceKm ?? 1e9) - (b.distanceKm ?? 1e9));
    }
    return { items };
  });
  route('GET', '/biz/mine', 'user', async ({ user }) => ({ items: (await db.many(`${LISTING_SQL} WHERE l.owner_id = $1 AND l.status <> 'removed' ORDER BY l.created_at`, [user.id])).map((l) => listingDto(l)) }));
  route('GET', '/biz/:id', 'user', async ({ user, params, query }) => {
    const l = await db.one(`${LISTING_SQL} WHERE l.id = $1 AND (l.status = 'approved' OR l.owner_id = $2)`, [params.id, user.id]);
    if (!l) throw notFound();
    const mine = await db.one('SELECT stars FROM biz_ratings WHERE listing_id = $1 AND user_id = $2', [l.id, user.id]);
    return { ...listingDto(l, query.lat != null ? Number(query.lat) : null, Number(query.lng)), myStars: mine ? mine.stars : null, mine: l.owner_id === user.id };
  });
  function listingInput(body) {
    const name = text(body.name, 80), area = text(body.area, 60), address = text(body.address, 200), city = text(body.city, 60) || 'Surat';
    if (!name || name.length < 2) throw bad('name', 'Enter the business name.');
    if (!area) throw bad('area', 'Choose the area.');
    if (!address) throw bad('address', 'Enter the address.');
    const lat = Number(body.lat), lng = Number(body.lng);
    if (!(Math.abs(lat) <= 90 && Math.abs(lng) <= 180) || (lat === 0 && lng === 0)) throw bad('pin', 'Put the pin on the map.');
    const phone = L.normPhone(body.phone);
    if (!phone) throw bad('phone', 'Enter a 10-digit phone number.');
    const whatsapp = body.whatsapp ? L.normPhone(body.whatsapp) : null;
    const hours = {};
    for (const d of ['1', '2', '3', '4', '5', '6', '7']) {
      const h = body.hours && body.hours[d];
      if (h === null || h === false) hours[d] = null;
      else if (Array.isArray(h) && h.length === 2 && h.every((x) => /^\d{1,2}:\d{2}$/.test(x))) hours[d] = h;
    }
    return { name, area, address, city, lat, lng, phone, whatsapp, hours, photo: body.photoId || null, category: String(body.category || 'other') };
  }
  route('POST', '/biz', 'user', async ({ user, body }) => {
    if (!body.consent) throw bad('consent', 'Tick that the details are correct and can be shown to JalLink users.');
    const i = listingInput(body);
    if (!(await db.one('SELECT 1 FROM biz_categories WHERE code = $1 AND active', [i.category]))) throw bad('category', 'Choose a category.');
    const n = await db.one(`SELECT count(*)::int AS n FROM biz_listings WHERE owner_id = $1 AND status <> 'removed'`, [user.id]);
    if (n.n >= 3) throw conflict('limit', 'You can list up to 3 businesses.');
    if (i.photo && !(await db.one(`SELECT 1 FROM files WHERE id = $1 AND owner_id = $2 AND purpose = 'business'`, [i.photo, user.id]))) throw bad('photo');
    const r = await db.one(`INSERT INTO biz_listings(owner_id, name, category, city, area, address, lat, lng, phone, whatsapp, hours, photo, consent_at) VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12, now()) RETURNING id`,
      [user.id, i.name, i.category, i.city, i.area, i.address, i.lat, i.lng, i.phone, i.whatsapp, JSON.stringify(i.hours), i.photo]);
    return { id: r.id, status: 'pending', message: 'Sent to JalLink. It shows in Business Contact after we check it (usually within a day).' };
  });
  route('PUT', '/biz/:id', 'user', async ({ user, params, body }) => {
    const l = await db.one(`SELECT * FROM biz_listings WHERE id = $1 AND owner_id = $2 AND status <> 'removed'`, [params.id, user.id]);
    if (!l) throw notFound();
    if (body.closedUntil !== undefined || body.hoursOnly) {
      // Hours and "closed till" change at once, without a new check.
      const hours = body.hours ? listingInput({ ...l, ...body, photoId: l.photo, lat: l.lat, lng: l.lng }).hours : l.hours;
      const until = body.closedUntil && /^\d{4}-\d{2}-\d{2}$/.test(body.closedUntil) ? body.closedUntil : null;
      await db.query('UPDATE biz_listings SET hours = $2, closed_until = $3 WHERE id = $1', [l.id, JSON.stringify(hours), until]);
      return { ok: true, status: l.status };
    }
    const i = listingInput(body);
    await db.query(`UPDATE biz_listings SET name = $2, category = $3, city = $4, area = $5, address = $6, lat = $7, lng = $8, phone = $9, whatsapp = $10, hours = $11, photo = COALESCE($12, photo),
      status = CASE WHEN status = 'suspended' THEN status ELSE 'pending' END, reason = NULL WHERE id = $1`,
      [l.id, i.name, i.category, i.city, i.area, i.address, i.lat, i.lng, i.phone, i.whatsapp, JSON.stringify(i.hours), i.photo]);
    return { ok: true, status: l.status === 'suspended' ? 'suspended' : 'pending' };
  });
  route('DELETE', '/biz/:id', 'user', async ({ user, params }) => {
    const r = await db.query(`UPDATE biz_listings SET status = 'removed', removed_at = now() WHERE id = $1 AND owner_id = $2 AND status <> 'removed'`, [params.id, user.id]);
    if (!r.rowCount) throw notFound();
    return { ok: true };
  });
  route('POST', '/biz/:id/rate', 'user', async ({ user, params, body }) => {
    const stars = Math.round(Number(body.stars));
    if (!(stars >= 1 && stars <= 5)) throw bad('stars', 'Choose 1 to 5 stars.');
    const l = await db.one(`SELECT owner_id FROM biz_listings WHERE id = $1 AND status = 'approved'`, [params.id]);
    if (!l) throw notFound();
    if (l.owner_id === user.id) throw bad('own', 'You can’t rate your own business.');
    await db.query(`INSERT INTO biz_ratings(listing_id, user_id, stars) VALUES ($1,$2,$3) ON CONFLICT (listing_id, user_id) DO UPDATE SET stars = EXCLUDED.stars, created_at = now()`, [params.id, user.id, stars]);
    return { ok: true };
  });
  route('POST', '/biz/:id/report', 'user', async ({ user, params, body }) => {
    const reason = ['wrong_number', 'closed'].includes(body.reason) ? body.reason : null;
    if (!reason) throw bad('reason');
    if (!(await db.one(`SELECT 1 FROM biz_listings WHERE id = $1 AND status = 'approved'`, [params.id]))) throw notFound();
    if (await db.one(`SELECT 1 FROM biz_reports WHERE listing_id = $1 AND user_id = $2 AND status = 'open'`, [params.id, user.id])) return { ok: true };
    await db.query('INSERT INTO biz_reports(listing_id, user_id, reason, note) VALUES ($1,$2,$3,$4)', [params.id, user.id, reason, text(body.note, 300)]);
    return { ok: true };
  });

  // ================================================================ partner: Today / Tomorrow
  // Tomorrow can be switched between 12:00 and 24:00 today (advance leave, no penalty; customers go to
  // a nearby partner). Today OFF is a same-day leave: allowed, recorded, and JalLink is told.
  route('GET', '/partner/days', 'partner', async ({ partner }) => {
    const s = await S();
    const { hour } = L.istParts();
    const t1 = L.addDays(L.today(), 1);
    return { today: (await ops.isOff(db, partner.id, L.today())) || 'on', tomorrow: (await ops.isOff(db, partner.id, t1)) || 'on',
      tomorrowOpen: hour >= s.tomorrow_toggle.from && hour < s.tomorrow_toggle.to, window: s.tomorrow_toggle, suspendedUntil: partner.suspended_until ? L.dstr(partner.suspended_until) : null,
      history: await db.many(`SELECT date::text, how, set_at FROM partner_days WHERE partner_id = $1 ORDER BY date DESC LIMIT 60`, [partner.id]) };
  });
  route('PUT', '/partner/days', 'owner', async ({ partner, body }) => db.tx(async (t) => {
    const s = await S();
    const { hour } = L.istParts();
    const which = body.day === 'today' ? 'today' : body.day === 'tomorrow' ? 'tomorrow' : null;
    if (!which) throw bad('day');
    const date = which === 'today' ? L.today() : L.addDays(L.today(), 1);
    const cur = await ops.isOff(t, partner.id, date);
    if (cur === 'suspended') throw conflict('suspended', 'You are suspended on this day. Customers are with nearby partners.');
    if (which === 'tomorrow' && !(hour >= s.tomorrow_toggle.from && hour < s.tomorrow_toggle.to)) throw conflict('closed', `Tomorrow can be changed between ${s.tomorrow_toggle.from}:00 and midnight.`);
    const on = !!body.on;
    if (on) {
      if (!cur) return { ok: true, day: which, state: 'on' };
      await t.query('DELETE FROM partner_days WHERE partner_id = $1 AND date = $2', [partner.id, date]);
      const back = await ops.takeBack(t, partner.id, date);
      return { ok: true, day: which, state: 'on', back };
    }
    if (cur) return { ok: true, day: which, state: 'off' };
    await t.query(`INSERT INTO partner_days(partner_id, date, how) VALUES ($1,$2,$3)`, [partner.id, date, which === 'today' ? 'same_day' : 'advance']);
    if (which === 'today') {
      const done = await t.one(`SELECT count(*)::int AS n FROM deliveries WHERE partner_id = $1 AND date = $2 AND status = 'delivered'`, [partner.id, date]);
      await t.query(`INSERT INTO support_requests(user_id, kind, message, category) VALUES ($1, 'other', $2, 'Partner')`,
        [partner.owner_id, `${partner.business_name} turned TODAY off (same-day leave). ${done.n} stops were already delivered.`]);
    }
    const r = await ops.coverOffDays(t, date);
    return { ok: true, day: which, state: 'off', moved: r.moved, notCovered: r.stuck };
  }));
  route('POST', '/partner/location', 'partner', async ({ partner, body }) => {
    const lat = Number(body.lat), lng = Number(body.lng);
    if (!(Math.abs(lat) <= 90 && Math.abs(lng) <= 180)) throw bad('pin');
    await db.query('UPDATE partners SET last_lat = $2, last_lng = $3, last_at = $4 WHERE id = $1', [partner.id, lat, lng, L.clock.now()]);
    return { ok: true };
  });
  route('PUT', '/partner/vehicle', 'owner', async ({ partner, body }) => {
    const v = ['tempo', 'two_wheeler', 'other'].includes(body.vehicle) ? body.vehicle : null;
    if (!v) throw bad('vehicle', 'Choose your vehicle.');
    await db.query('UPDATE partners SET vehicle = $2 WHERE id = $1', [partner.id, v]);
    return { ok: true };
  });
  route('PUT', '/partner/photo', 'owner', async ({ user, partner, body }) => {
    if (!(await db.one(`SELECT 1 FROM files WHERE id = $1 AND owner_id = $2 AND purpose = 'partner_photo'`, [body.fileId, user.id]))) throw bad('photo');
    await db.query('UPDATE partners SET photo = $2 WHERE id = $1', [partner.id, body.fileId]);
    return { ok: true, url: `/files/${body.fileId}` };
  });

  // ================================================================ partner: live orders
  route('GET', '/partner/live', 'owner', async ({ partner }) => ({
    items: (await db.many(`SELECT b.id, b.bottles, b.price, b.address, b.lat, b.lng, b.own_until, b.status, b.created_at, o.partner_id = b.partner_id AS own
      FROM bulk_offers o JOIN bulk_orders b ON b.id = o.bulk_id WHERE o.partner_id = $1 AND o.status = 'open' AND b.status IN ('requested','broadcast') ORDER BY b.created_at`, [partner.id]))
      .map((b) => ({ ...b, earn: b.bottles * b.price, area: String(b.address || '').split(',').slice(-2).join(',').trim() })),
  }));
  route('POST', '/partner/live/:id/accept', 'owner', async ({ partner, params }) => db.tx((t) => ops.liveAccept(t, params.id, partner)));
  route('POST', '/partner/live/:id/decline', 'owner', async ({ partner, params }) => {
    await db.query(`UPDATE bulk_offers SET status = 'declined' WHERE bulk_id = $1 AND partner_id = $2 AND status = 'open'`, [params.id, partner.id]);
    return { ok: true };
  });

  // ================================================================ partner: wallet summary
  route('GET', '/partner/wallet/summary', 'owner', async ({ partner, query }) => {
    const period = ['today', 'week', 'month', 'all'].includes(query.period) ? query.period : 'today';
    const today = L.today();
    const from = period === 'today' ? today : period === 'week' ? L.addDays(today, -6) : period === 'month' ? today.slice(0, 8) + '01' : '2000-01-01';
    const w = await core.wallet(db, partner.id);
    const del = await db.one(`SELECT COALESCE(SUM(d.bottles * d.price) FILTER (WHERE d.status IN ('scheduled','delivered','disputed')),0)::int AS estimated,
        COALESCE(SUM(d.bottles) FILTER (WHERE d.status = 'delivered'),0)::int AS bottles FROM deliveries d WHERE d.partner_id = $1 AND d.date BETWEEN $2 AND $3`, [partner.id, from, today]);
    const led = await db.one(`SELECT
        COALESCE(SUM(w.amount) FILTER (WHERE w.kind = 'delivery' AND w.available_at <= now()),0)::int AS credited,
        COALESCE(SUM(w.amount) FILTER (WHERE w.kind = 'delivery' AND (w.available_at IS NULL OR w.available_at > now())),0)::int AS pending,
        COALESCE(SUM(w.amount) FILTER (WHERE w.kind IN ('stage_bonus','referral_bonus')),0)::int AS bonus,
        COALESCE(-SUM(w.amount) FILTER (WHERE w.kind = 'platform_charge'),0)::int AS platform,
        COALESCE(-SUM(w.amount) FILTER (WHERE w.kind = 'penalty'),0)::int AS penalty,
        COALESCE(SUM(w.amount) FILTER (WHERE w.kind = 'adjust'),0)::int AS adjust
      FROM wallet_ledger w LEFT JOIN deliveries d ON d.id = w.delivery_id
      WHERE w.partner_id = $1 AND COALESCE(d.date, CASE WHEN w.kind = 'platform_charge' THEN w.ref::date END, (w.created_at AT TIME ZONE 'Asia/Kolkata')::date) BETWEEN $2 AND $3`, [partner.id, from, today]);
    const days = await db.many(`SELECT d.date::text, SUM(d.bottles)::int AS bottles, SUM(w.amount)::int AS amount FROM wallet_ledger w JOIN deliveries d ON d.id = w.delivery_id
      WHERE w.partner_id = $1 AND d.date BETWEEN $2 AND $3 GROUP BY d.date ORDER BY d.date DESC LIMIT 62`, [partner.id, from, today]);
    const charges = await db.many(`SELECT ref AS date, -amount AS amount FROM wallet_ledger WHERE partner_id = $1 AND kind = 'platform_charge' AND ref BETWEEN $2 AND $3`, [partner.id, from, today]);
    const wds = await db.many(`SELECT id, amount, status, utr, requested_at, sent_at FROM withdrawals WHERE partner_id = $1 ORDER BY requested_at DESC LIMIT 30`, [partner.id]);
    const p = await db.one('SELECT bank_last4, bank_ifsc, bank_holder FROM partners WHERE id = $1', [partner.id]);
    const pendingBank = await db.one(`SELECT last4, created_at FROM bank_changes WHERE partner_id = $1 AND status = 'requested'`, [partner.id]);
    const deductions = led.platform + led.penalty;
    return { period, from, to: today, balance: w.available, tiles: { estimated: del.estimated, credited: led.credited, pending: led.pending, bottles: del.bottles },
      bonus: led.bonus, deductions: { platform: led.platform, penalty: led.penalty, total: deductions }, net: led.credited + led.bonus + led.adjust - deductions,
      days: days.map((d) => ({ ...d, charge: (charges.find((c) => c.date === d.date) || {}).amount || 0 })),
      withdrawals: wds.map((x) => ({ ...x, label: { requested: 'Processing', processing: 'Processing', sent: 'Sent to bank', failed: 'Failed' }[x.status] || x.status })),
      bank: p.bank_last4 ? { last4: p.bank_last4, ifsc: p.bank_ifsc, holder: p.bank_holder } : null, bankChange: pendingBank };
  });
  route('GET', '/partner/wallet/day/:date', 'owner', async ({ partner, params }) => {
    if (!/^\d{4}-\d{2}-\d{2}$/.test(params.date)) throw bad('date');
    const rows = await db.many(`SELECT d.id, d.bottles, d.price, d.status, d.delivered_at, d.extra, d.bulk_id IS NOT NULL AS bulk, u.name, c.society, c.flat, w.amount, w.available_at
      FROM deliveries d JOIN users u ON u.id = d.customer_id JOIN customers c ON c.user_id = d.customer_id LEFT JOIN wallet_ledger w ON w.delivery_id = d.id AND w.kind = 'delivery'
      WHERE d.partner_id = $1 AND d.date = $2 AND d.status <> 'cancelled' ORDER BY d.delivered_at NULLS LAST`, [partner.id, params.date]);
    const charge = await db.one(`SELECT -amount AS n FROM wallet_ledger WHERE partner_id = $1 AND kind = 'platform_charge' AND ref = $2`, [partner.id, params.date]);
    return { date: params.date, items: rows.map((r) => ({ id: r.id, customer: r.name, place: [r.flat, r.society].filter(Boolean).join(', '), bottles: r.bottles, amount: r.amount ?? r.bottles * r.price,
      status: r.status, at: r.delivered_at, credited: !!(r.available_at && new Date(r.available_at) <= L.clock.now()), extra: r.extra, bulk: r.bulk })),
      total: rows.reduce((a, r) => a + (r.amount || 0), 0), charge: charge ? charge.n : 0 };
  });

  // ================================================================ partner: documents
  route('GET', '/partner/documents', 'partner', async ({ partner }) => {
    const rows = await db.many('SELECT kind, number_last4, file, status, reason, updated_at FROM partner_documents WHERE partner_id = $1', [partner.id]);
    const items = DOC_KINDS.map((k) => { const r = rows.find((x) => x.kind === k); return { kind: k, name: DOC_NAMES[k], status: r ? r.status : 'missing', last4: r && r.number_last4, reason: r && r.reason, file: r && r.file ? `/files/${r.file}` : null, updatedAt: r && r.updated_at }; });
    return { items, done: items.filter((x) => x.status === 'verified').length, total: DOC_KINDS.length };
  });
  route('PUT', '/partner/documents/:kind', 'owner', async ({ user, partner, params, body }) => {
    const kind = params.kind;
    if (!DOC_KINDS.includes(kind)) throw notFound();
    if (!(await db.one(`SELECT 1 FROM files WHERE id = $1 AND owner_id = $2 AND purpose = 'document'`, [body.fileId, user.id]))) throw bad('file', 'Upload a photo of the document.');
    let num = body.number != null ? String(body.number).toUpperCase().replace(/\s/g, '') : null;
    const rules = { aadhaar: [/^\d{12}$/, 'Enter the 12-digit Aadhaar number.'], pan: [/^[A-Z]{5}\d{4}[A-Z]$/, 'Enter a valid PAN.'], gst: [/^\d{2}[A-Z]{5}\d{4}[A-Z][A-Z0-9]Z[A-Z0-9]$/, 'Enter a valid 15-character GSTIN.'],
      rc: [/^[A-Z]{2}\d{1,2}[A-Z]{0,3}\d{4}$/, 'Enter the vehicle number like GJ05AB1234.'], licence: [/^[A-Z0-9-]{8,20}$/, 'Enter the licence number.'] };
    if (rules[kind]) { if (!num || !rules[kind][0].test(num)) throw bad('number', rules[kind][1]); } else num = null;
    await db.query(`INSERT INTO partner_documents(partner_id, kind, number_enc, number_last4, file, status, reason, updated_at) VALUES ($1,$2,$3,$4,$5,'pending',NULL, now())
      ON CONFLICT (partner_id, kind) DO UPDATE SET number_enc = EXCLUDED.number_enc, number_last4 = EXCLUDED.number_last4, file = EXCLUDED.file, status = 'pending', reason = NULL, updated_at = now()`,
      [partner.id, kind, num ? L.encrypt(num) : null, num ? num.slice(-4) : null, body.fileId]);
    return { ok: true, status: 'pending' };
  });

  // ================================================================ partner: records
  route('GET', '/partner/notices', 'partner', async ({ partner }) => ({
    items: (await db.many(`SELECT n.*, d.date::text AS ddate FROM notices n LEFT JOIN deliveries d ON d.id = n.delivery_id WHERE n.partner_id = $1 ORDER BY n.created_at DESC LIMIT 100`, [partner.id]))
      .map((n) => ({ id: n.id, kind: n.kind, title: ops.noticeLabel(n.kind), details: n.details, date: n.ddate, explanation: n.explanation, explainBy: n.explain_by,
        canExplain: n.status === 'open' && !n.explanation && new Date(n.explain_by) > L.clock.now(), status: n.status, amount: n.amount, at: n.created_at })),
  }));
  route('POST', '/partner/notices/:id/explain', 'owner', async ({ partner, params, body }) => {
    const msg = text(body.explanation, 1000);
    if (!msg || msg.length < 5) throw bad('explanation', 'Write what happened.');
    const r = await db.query(`UPDATE notices SET explanation = $3, explained_at = now() WHERE id = $1 AND partner_id = $2 AND status = 'open' AND explanation IS NULL AND explain_by > now()`, [params.id, partner.id, msg]);
    if (!r.rowCount) throw conflict('closed', 'The time to explain is over, or it was already explained.');
    return { ok: true };
  });
  route('GET', '/partner/statements', 'owner', async ({ partner }) => ({
    months: await db.many(`SELECT to_char(COALESCE(d.date, (w.created_at AT TIME ZONE 'Asia/Kolkata')::date), 'YYYY-MM') AS month,
        COALESCE(SUM(w.amount) FILTER (WHERE w.kind = 'delivery'),0)::int AS deliveries, COALESCE(SUM(d.bottles) FILTER (WHERE w.kind = 'delivery'),0)::int AS bottles,
        COALESCE(SUM(w.amount) FILTER (WHERE w.kind IN ('stage_bonus','referral_bonus')),0)::int AS bonus,
        COALESCE(-SUM(w.amount) FILTER (WHERE w.kind IN ('platform_charge','penalty')),0)::int AS deductions,
        COALESCE(-SUM(w.amount) FILTER (WHERE w.kind = 'withdrawal'),0)::int AS withdrawn
      FROM wallet_ledger w LEFT JOIN deliveries d ON d.id = w.delivery_id WHERE w.partner_id = $1 GROUP BY 1 ORDER BY 1 DESC LIMIT 24`, [partner.id]),
  }));

  // ================================================================ partner: stage choice
  route('POST', '/partner/stage/:id/choice', 'owner', async ({ partner, params, body }) => {
    const c = ['mediclaim', 'school'].includes(body.choice) ? body.choice : null;
    if (!c) throw bad('choice', 'Choose mediclaim or school fees.');
    const r = await db.query(`UPDATE stage_events SET choice = $3 WHERE id = $1 AND partner_id = $2 AND reward = 0 AND status IN ('to_approve','to_arrange')`, [params.id, partner.id, c]);
    if (!r.rowCount) throw conflict('closed', 'This reward is already arranged.');
    return { ok: true };
  });
};
