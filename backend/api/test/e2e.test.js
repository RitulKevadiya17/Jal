'use strict';
// End-to-end money and rules test. Needs a fresh database in TEST_DATABASE_URL.
const assert = require('assert');
const { spawn } = require('child_process');
const path = require('path');
const DB = process.env.TEST_DATABASE_URL || 'postgresql://postgres:pw@127.0.0.1:5444/jv3';
const PORT = 8099, BASE = `http://127.0.0.1:${PORT}`;
let srv;
const log = (...a) => console.log('  ·', ...a);

async function call(method, p, body, token) {
  const r = await fetch(BASE + p, { method, headers: { 'content-type': 'application/json', ...(token ? { authorization: 'Bearer ' + token } : {}) }, body: body ? JSON.stringify(body) : undefined });
  const j = await r.json();
  return { ...j, http: r.status };
}
const ok = async (method, p, body, token) => { const r = await call(method, p, body, token); if (r.http !== 200) throw new Error(`${method} ${p} → ${r.http} ${r.error}: ${r.message}`); return r; };
const fails = async (code, method, p, body, token) => { const r = await call(method, p, body, token); assert.notStrictEqual(r.http, 200, `${p} should fail with ${code}`); if (code) assert.strictEqual(r.error, code, `${p}: expected ${code}, got ${r.error} (${r.message})`); return r; };
const clock = (iso) => ok('POST', '/test/clock', { now: iso });
const jobs = () => ok('POST', '/test/jobs', {});
async function login(phone, role) { await ok('POST', '/auth/otp', { phone }); return (await ok('POST', '/auth/verify', { phone, code: '1234', role })).token; }
// Confirm at the customer's door (the stop carries the customer's pin).
const deliver = (s, token, extra = {}) => ok('POST', `/partner/deliveries/${s.id}/delivered`, { lat: s.lat, lng: s.lng, ...extra }, token);
async function adminLogin(phone) { await ok('POST', '/admin/auth/otp', { phone }); return (await ok('POST', '/admin/auth/verify', { phone, code: '1234' })).token; }

(async () => {
  srv = spawn('node', [path.join(__dirname, '..', 'src', 'app.js')], { env: { ...process.env, DATABASE_URL: DB, PORT, ALLOW_TEST_CLOCK: '1', NO_JOBS: '1', NO_RATE_LIMIT: '1', ADMIN_OWNER_PHONE: '9000000001', JWT_SECRET: 'test', RAZORPAY_WEBHOOK_SECRET: 'whsec_test' }, stdio: ['ignore', 'ignore', 'inherit'] });
  for (let i = 0; i < 50; i++) { try { await fetch(BASE + '/health'); break; } catch { await new Promise((r) => setTimeout(r, 150)); } }

  // Monday 4 Jan 2027, 10:00 IST
  await clock('2027-01-04T10:00:00+05:30');
  const A = await adminLogin('9000000001');
  await fails('forbidden', 'POST', '/admin/auth/otp', { phone: '9000000009' });
  await ok('POST', '/admin/managers', { name: 'Harshit Patel', phone: '9800000011' }, A);
  log('admin and manager ready');

  // ---------------- Partner A sets up, adds areas, gets approved
  const PA = await login('9000000101', 'partner');
  await fails('setup_required', 'GET', '/partner/today', null, PA);
  await fails('agree', 'POST', '/partner/setup', { name: 'Ramesh Patel', businessName: 'Shree Water' }, PA);
  const setup = await ok('POST', '/partner/setup', { name: 'Ramesh Patel', businessName: 'Shree Water', waterSource: 'Own RO plant', agree: true, managerPhone: '9800000011' }, PA);
  assert.match(setup.code, /^JL-P\d{4}$/);
  await ok('POST', '/partner/areas', { kind: 'circle', name: 'Adajan', lat: 21.2, lng: 72.8, radiusKm: 2, priceNormal: 20, priceUpper: 23 }, PA);
  await ok('POST', '/partner/areas', { kind: 'pincode', pincode: '395009', priceNormal: 22, priceUpper: 25 }, PA);
  await fails('incomplete', 'POST', `/admin/partners/${setup.partnerId}/approve`, {}, A);
  await ok('PUT', '/partner/settings', { slots: ['morning', 'evening'] }, PA);
  await ok('POST', `/admin/partners/${setup.partnerId}/approve`, {}, A);
  const pme = await ok('GET', '/partner/me', null, PA);
  assert.strictEqual(pme.partner.status, 'approved');
  log('partner A approved', pme.partner.code);

  // ---------------- Customer 1: address, partners near, quote
  const C1 = await login('9000000201', 'customer');
  await ok('PUT', '/me/address', { name: 'Ritul', lat: 21.201, lng: 72.801, society: 'Om Residency', flat: 'B-204', area: 'Adajan', city: 'Surat', pincode: '395009', floor: 3, hasLift: false, managerPhone: '9800000011' }, C1);
  const near = await ok('GET', '/partners/near', null, C1);
  assert.strictEqual(near.partners.length, 1); assert.strictEqual(near.partners[0].price, 2300); assert.strictEqual(near.partners[0].layer, 'circle');
  const pid = near.partners[0].partnerId;
  const q = await ok('POST', '/plans/quote', { partnerId: pid, bottles: 28, schedule: 'daily', perDelivery: 1, slot: 'morning' }, C1);
  assert.strictEqual(q.validDays, 60); assert.strictEqual(q.bill.amount, 74400); assert.strictEqual(q.bill.fee, 10000); assert.strictEqual(q.freeAvailable, 0);
  await fails('plan', 'POST', '/plans/quote', { partnerId: pid, bottles: 20, schedule: 'daily', slot: 'morning' }, C1);
  log('quote: 28 × ₹23 + ₹100 fee = ₹744, valid 60 days');

  // Ask for a Benefits plan; payment held; partner accepts; money captured.
  const req1 = await ok('POST', '/plans', { partnerId: pid, bottles: 28, schedule: 'daily', perDelivery: 1, slot: 'morning' }, C1);
  assert.strictEqual(req1.payment.amount, 74400);
  assert.ok(Math.abs(new Date(req1.expiresAt) - new Date('2027-01-04T11:00:00+05:30')) < 60e3, 'expires 1 hour later');
  await ok('POST', `/payments/${req1.payment.id}/confirm`, {}, C1);
  await fails('request_open', 'POST', '/plans', { partnerId: pid, bottles: 14, schedule: 'daily', slot: 'morning' }, C1);
  const reqs = await ok('GET', '/partner/requests', null, PA);
  assert.strictEqual(reqs.plans.length, 1);
  const acc = await ok('POST', `/partner/requests/plan/${req1.planId}/accept`, {}, PA);
  assert.strictEqual(acc.start, '2027-01-05');
  let me1 = await ok('GET', '/me', null, C1);
  assert.strictEqual(me1.mode, 'direct'); assert.strictEqual(me1.freeBottles, 0); assert.strictEqual(me1.plan.validTill, '2027-03-05'); assert.strictEqual(me1.plan.left, 28);
  assert.strictEqual(me1.manager.name, 'Harshit Patel');
  log('C1 plan active from 5 Jan, valid till 5 Mar');

  // ---------------- Customer 2: Direct; declined (released); second request expires
  const C2 = await login('9000000202', 'customer');
  await ok('PUT', '/me/address', { name: 'Priya', lat: 21.2005, lng: 72.8005, society: 'Om Residency', flat: 'A-1', area: 'Adajan', pincode: '395009', floor: 0 }, C2);
  const q2 = await ok('POST', '/plans/quote', { partnerId: pid, bottles: 14, schedule: 'alternate', slot: 'evening' }, C2);
  assert.strictEqual(q2.validDays, 60); assert.strictEqual(q2.bill.amount, 38000);
  const r2 = await ok('POST', '/plans', { partnerId: pid, bottles: 14, schedule: 'alternate', slot: 'evening' }, C2);
  await ok('POST', `/payments/${r2.payment.id}/confirm`, {}, C2);
  await ok('POST', `/partner/requests/plan/${r2.planId}/decline`, {}, PA);
  const pays2 = await ok('GET', '/payments', null, C2);
  assert.strictEqual(pays2.payments[0].status, 'released');
  const r2b = await ok('POST', '/plans', { partnerId: pid, bottles: 14, schedule: 'alternate', slot: 'evening' }, C2);
  assert.strictEqual(r2b.bill.extra, 0);
  await ok('POST', `/payments/${r2b.payment.id}/confirm`, {}, C2);
  await clock('2027-01-04T11:05:00+05:30'); await jobs();
  assert.strictEqual((await ok('GET', '/payments', null, C2)).payments[0].status, 'released');
  const me2 = await ok('GET', '/me', null, C2); assert.strictEqual(me2.lastDeclined.status, 'expired');
  log('C2 Direct: declined and expired requests both released');

  // C2 again, accepted (Direct, alternate days)
  const r2c = await ok('POST', '/plans', { partnerId: pid, bottles: 14, schedule: 'alternate', slot: 'evening' }, C2);
  await ok('POST', `/payments/${r2c.payment.id}/confirm`, {}, C2);
  await ok('POST', `/partner/requests/plan/${r2c.planId}/accept`, {}, PA);

  // ---------------- Invite: C3 joins with C1's code (once; not your own)
  const C3 = await login('9000000203', 'customer');
  const inv1 = await ok('GET', '/invite', null, C1);
  assert.match(inv1.code, /^JL-[A-Z0-9]{4}$/); assert.strictEqual(inv1.max, 15);
  const inv3 = await ok('GET', '/invite', null, C3);
  await fails('code', 'POST', '/invite/code', { code: inv3.code }, C3);
  await fails('code', 'POST', '/invite/code', { code: 'JL-0000' }, C3);
  await ok('POST', '/invite/code', { code: inv1.code.toLowerCase() }, C3);
  await fails('done', 'POST', '/invite/code', { code: inv1.code }, C3);
  await fails('code', 'POST', '/invite/code', { code: inv3.code }, C1); // C1 invited C3: no circle
  assert.strictEqual((await ok('GET', '/invite', null, C1)).friends[0].name, 'A friend'); // no name yet
  // A new address needs an area and a 6-digit pincode (they decide which partners can serve it).
  await fails('pincode', 'PUT', '/me/address', { name: 'Hardik', lat: 21.199, lng: 72.799, flat: 'C-5', area: 'Adajan', floor: 1 }, C3);
  await fails('pincode', 'PUT', '/me/address', { name: 'Hardik', lat: 21.199, lng: 72.799, flat: 'C-5', area: 'Adajan', pincode: '39500', floor: 1 }, C3);
  await fails('area', 'PUT', '/me/address', { name: 'Hardik', lat: 21.199, lng: 72.799, flat: 'C-5', area: ' ', pincode: '395009', floor: 1 }, C3);
  await ok('PUT', '/me/address', { name: 'Hardik', lat: 21.199, lng: 72.799, flat: 'C-5', road: '  Palanpur   Patiya Road ', area: 'Adajan', pincode: '395009', floor: 1, deliveryNote: 'Call at the gate' }, C3);
  const me3 = await ok('GET', '/me', null, C3);
  assert.strictEqual(me3.address.road, 'Palanpur Patiya Road');
  assert.strictEqual(me3.address.deliveryNote, 'Call at the gate');
  assert.strictEqual(me3.address.pincode, '395009');
  const areas3 = await ok('GET', '/geo/areas?lat=21.199&lng=72.799&area=Adajan&pincode=395009', null, C3);
  assert.strictEqual(areas3.areas[0].name, 'Adajan');
  assert.strictEqual(areas3.areas[0].source, 'pin');
  assert.ok(areas3.areas[0].partners >= 1, 'partner A serves the pin');
  assert.ok(!areas3.areas.some((a) => a.source === 'city'), 'no static city list');
  // Two customers near each other chose the same area: it is suggested to a third person nearby.
  const areasNear = await ok('GET', '/geo/areas?lat=21.2002&lng=72.8002', null, C3);
  assert.ok(areasNear.areas.some((a) => a.name === 'Adajan' && a.source === 'learned'), 'learned from customers nearby');
  assert.strictEqual(areas3.areas.filter((a) => a.name.toLowerCase() === 'adajan').length, 1, 'no duplicates');
  // Outside the cities JalLink runs in: no address is saved, the person joins the waitlist from the map pin.
  const C9 = await login('9000000299', 'customer');
  await fails('pin', 'POST', '/waitlist', { lat: 0, lng: 0 }, C9);
  await ok('POST', '/waitlist', { lat: 23.0225, lng: 72.5714, city: '  Ahmedabad ', area: 'Navrangpura', pincode: '380009' }, C9);
  await ok('POST', '/waitlist', { lat: 23.0225, lng: 72.5714, city: 'Ahmedabad', area: 'Navrangpura', pincode: 'x' }, C9); // asking twice keeps one row
  const todayW = await ok('GET', '/admin/today', null, A);
  assert.ok(todayW.waiting.some((w) => w.city === 'Ahmedabad' && w.area === 'Navrangpura' && w.n === 1), 'waitlist by city on Today');
  await fails('value', 'PUT', '/admin/settings', { changes: { launched_cities: [] } }, A);
  await ok('PUT', '/admin/settings', { changes: { launched_cities: ['Surat', 'Vadodara'] } }, A);
  const r3 = await ok('POST', '/plans', { partnerId: pid, bottles: 14, schedule: 'daily', slot: 'morning' }, C3);
  assert.strictEqual(r3.payment.amount, 28000 + 10000);
  await ok('POST', `/payments/${r3.payment.id}/confirm`, {}, C3);

  // Team member Vijay, partner accepts C3 for Vijay's route
  await ok('POST', '/partner/team', { name: 'Vijay Rathod', phone: '9000000102' }, PA);
  const PV = await login('9000000102', 'partner');
  const vme = await ok('GET', '/partner/me', null, PV);
  assert.strictEqual(vme.role, 'member'); assert.strictEqual(vme.user.emergencyPhone, '+919000000101');
  await fails('forbidden', 'GET', '/partner/wallet', null, PV);
  const team = await ok('GET', '/partner/team', null, PA);
  const vijay = team.team.find((m) => m.name === 'Vijay Rathod'), owner = team.team.find((m) => m.role === 'owner');
  await ok('POST', `/partner/requests/plan/${r3.planId}/accept`, { memberId: vijay.id }, PA);

  assert.strictEqual((await ok('GET', '/free-bottles', null, C1)).balance, 0, 'a friend joining gives nothing');
  log('C3 joined with C1’s code; first plan gives no free bottle');

  // ---------------- Day changes and cut-off
  await ok('POST', '/plan/day', { date: '2027-01-06', bottles: 2 }, C1);
  await ok('POST', '/plan/day', { date: '2027-01-07', bottles: 0 }, C1);
  await clock('2027-01-05T20:30:00+05:30');
  await fails('locked', 'POST', '/plan/day', { date: '2027-01-06', bottles: 3 }, C1);
  await fails('pause_limit', 'POST', '/plan/pause', { from: '2027-01-10', days: 16 }, C1);
  const pz = await ok('POST', '/plan/pause', { from: '2027-01-10', days: 3 }, C1);
  assert.strictEqual(pz.validTill, '2027-03-08');
  log('day change, skip, cut-off and pause (+3 days) work');

  // ---------------- Tuesday 5 Jan: deliveries (morning)
  await clock('2027-01-05T07:00:00+05:30');
  let td = await ok('GET', '/partner/today', null, PA);
  assert.strictEqual(td.stops.length, 3); // C1 and C3 morning, C2 evening (alternate days start 5 Jan)
  const c1stop = td.stops.find((s) => s.customer === 'Ritul');
  await fails('off_duty', 'POST', `/partner/deliveries/${c1stop.id}/delivered`, {}, PA);
  await ok('POST', '/partner/duty', { on: true }, PA);
  await fails('no_location', 'POST', `/partner/deliveries/${c1stop.id}/delivered`, {}, PA);
  await fails('too_far', 'POST', `/partner/deliveries/${c1stop.id}/delivered`, { lat: 21.203, lng: 72.801 }, PA); // ~220 m away
  const dv = await ok('POST', `/partner/deliveries/${c1stop.id}/delivered`, { lat: 21.2014, lng: 72.801 }, PA); // ~45 m
  assert.ok(dv.awayM > 30 && dv.awayM < 100);
  const vt = await ok('GET', '/partner/today', null, PV);
  assert.ok(vt.stops.every((s) => s.member === 'Vijay Rathod'));
  await ok('POST', '/partner/duty', { on: true }, PV);
  for (const s of vt.stops) await deliver(s, PV);
  me1 = await ok('GET', '/me', null, C1);
  assert.strictEqual(me1.plan.left, 27); assert.strictEqual(me1.today.canReport, true);
  let w = await ok('GET', '/partner/wallet', null, PA);
  assert.strictEqual(w.checking, 2300 + 2000); assert.strictEqual(w.available, 0); // C1 ₹23, C3 ₹20 (floor 1)
  // Customer reports C1's delivery; partner says he'll bring it; brings it.
  await ok('POST', `/deliveries/${c1stop.id}/report`, { reason: 'not_received' }, C1);
  w = await ok('GET', '/partner/wallet', null, PA); assert.strictEqual(w.held, 2300);
  const dis = (await ok('GET', '/partner/today', null, PA)).stops.find((s) => s.id === c1stop.id).dispute;
  await ok('POST', `/partner/disputes/${dis.id}/reply`, { reply: 'will_deliver' }, PA);
  await clock('2027-01-05T09:30:00+05:30');
  const rd = await deliver(c1stop, PA);
  assert.strictEqual(rd.redelivered, true);
  await clock('2027-01-05T13:00:00+05:30');
  w = await ok('GET', '/partner/wallet', null, PA);
  assert.strictEqual(w.available, 2300 + 2000);
  log('delivered, reported, brought again; wallet ₹43 available after the 3-hour check');

  // C2's evening stop is missed (never marked) → after 11:30 PM: missed, plan +1 day.
  const c2before = (await ok('GET', '/plan', null, C2)).plan.validTill;
  await clock('2027-01-05T23:40:00+05:30'); await jobs();
  const c2after = (await ok('GET', '/plan', null, C2)).plan;
  assert.strictEqual(c2after.left, 14);
  assert.strictEqual(c2after.validTill > c2before, true);
  log('missed stop: bottle kept, plan +1 day');

  // ---------------- Wed 6 Jan: C1 gets 2 bottles; report not fixed by 9 PM → bottle back
  await clock('2027-01-06T07:00:00+05:30');
  td = await ok('GET', '/partner/today', null, PA);
  const c1b = td.stops.find((s) => s.customer === 'Ritul');
  assert.strictEqual(c1b.bottles, 2); assert.strictEqual(c1b.changed, true);
  await deliver(c1b, PA);
  await ok('POST', `/deliveries/${c1b.id}/report`, { reason: 'not_received' }, C1);
  await clock('2027-01-06T21:05:00+05:30'); await jobs();
  me1 = await ok('GET', '/me', null, C1);
  assert.strictEqual(me1.plan.left, 27);
  assert.strictEqual(me1.plan.validTill, '2027-03-09');
  w = await ok('GET', '/partner/wallet', null, PA);
  assert.strictEqual(w.available, 4300); assert.strictEqual(w.held, 0);
  log('unfixed report at 9 PM: 2 bottles back, plan +1 day, no pay for them');

  // Thursday 7 Jan was skipped by C1
  await clock('2027-01-07T07:00:00+05:30');
  td = await ok('GET', '/partner/today', null, PA);
  assert.ok(!td.stops.some((s) => s.customer === 'Ritul'));

  // ---------------- Renewals: C1 renews (no free bottles yet); friend C3 renews → C1 gets 1 free bottle
  const ren = await ok('POST', '/plans', { renew: true, bottles: 28, schedule: 'daily', slot: 'morning', useFree: true }, C1);
  assert.strictEqual(ren.payment.amount, 74400);
  const conf = await ok('POST', `/payments/${ren.payment.id}/confirm`, {}, C1);
  assert.strictEqual(conf.status, 'queued_active');
  me1 = await ok('GET', '/me', null, C1); assert.ok(me1.queued);
  const ren3 = await ok('POST', '/plans', { renew: true, bottles: 14, schedule: 'daily', slot: 'morning' }, C3);
  await ok('POST', `/payments/${ren3.payment.id}/confirm`, {}, C3);
  const fb1 = await ok('GET', '/free-bottles', null, C1);
  assert.strictEqual(fb1.balance, 1); assert.strictEqual(fb1.items[0].note, 'Ha*** renewed');
  // The free bottle counts ₹25 off the water at the next renewal; the ₹100 fee stays.
  const q1f = await ok('POST', '/plans/quote', { renew: true, bottles: 28, schedule: 'daily', slot: 'morning', useFree: true }, C1);
  assert.strictEqual(q1f.bill.amount, 74400 - 2500); assert.strictEqual(q1f.bill.free, 1); assert.strictEqual(q1f.withoutFree.amount, 74400);
  log('C1 renewed (queued); friend C3 renewed → C1 has 1 free bottle (₹25 off)');

  // ---------------- Stage bonus (admin lowers Gold to 4 bottles, ₹50)
  await ok('PUT', '/admin/settings', { changes: { stages: [{ code: 'gold', name: 'Gold', from: 4, reward_paise: 5000 }, { code: 'platinum', name: 'Platinum', from: 15001, reward_paise: 1000000 }, { code: 'jallink', name: 'JalLink Partner', from: 30001, reward_paise: 0, benefit: 'Family mediclaim or school fees' }] } }, A);
  const vt7 = await ok('GET', '/partner/today', null, PV);
  for (const s of vt7.stops) await deliver(s, PV);
  const owner7 = (await ok('GET', '/partner/today', null, PA)).stops.filter((s) => s.status === 'scheduled');
  for (const s of owner7) await deliver(s, PA);
  const st = await ok('GET', '/partner/stage', null, PA);
  assert.strictEqual(st.lifetime, 4); assert.strictEqual(st.stage, 'gold');
  const ast = await ok('GET', '/admin/stages', null, A);
  const ev = ast.events.find((e) => e.stage === 'gold');
  assert.strictEqual(ev.status, 'to_approve'); // rewards wait for JalLink to check
  await ok('POST', `/admin/stages/${ev.id}/done`, {}, A);
  w = await ok('GET', '/partner/wallet', null, PA);
  assert.ok(w.bonuses.some((b) => b.kind === 'stage_bonus' && b.amount === 5000));
  log('Gold reached; ₹50 bonus paid by admin');

  // ---------------- Withdraw: bank first, minimum, once a day, admin sends with UTR
  await fails('no_bank', 'POST', '/partner/withdraw', { amount: 20 }, PA);
  await fails('pan', 'PUT', '/partner/bank', { holder: 'Ramesh Patel', account: '123456789012', ifsc: 'SBIN0001234', pan: 'BAD' }, PA);
  await ok('POST', '/partner/bank/otp', {}, PA);
  await fails('wrong_code', 'PUT', '/partner/bank', { holder: 'Ramesh Patel', account: '123456789012', ifsc: 'SBIN0001234', pan: 'ABCDE1234F', code: '9999' }, PA);
  await ok('PUT', '/partner/bank', { holder: 'Ramesh Patel', account: '123456789012', ifsc: 'SBIN0001234', pan: 'ABCDE1234F', code: '1234' }, PA);
  await fails('amount', 'POST', '/partner/withdraw', { amount: 20 }, PA); // below ₹500
  await ok('PUT', '/admin/settings', { changes: { withdraw_min_paise: 1000 } }, A);
  // Map tiles: switchable from admin, checked, and read by the app before sign-in
  await fails('value', 'PUT', '/admin/settings', { changes: { map_tile_url: 'http://tiles.example.com/{z}/{x}/{y}.png' } }, A);
  await fails('value', 'PUT', '/admin/settings', { changes: { map_tile_url: 'https://tiles.example.com/map.png' } }, A);
  await ok('PUT', '/admin/settings', { changes: { map_tile_url: 'https://tiles.example.com/{z}/{x}/{y}.png?key=abc', map_attribution: '© Example maps' } }, A);
  const app = await ok('GET', '/public/app');
  assert.strictEqual(app.mapTiles.url, 'https://tiles.example.com/{z}/{x}/{y}.png?key=abc');
  assert.strictEqual(app.mapTiles.attribution, '© Example maps');
  await ok('POST', '/partner/withdraw', { amount: 50 }, PA);
  await fails('limit', 'POST', '/partner/withdraw', { amount: 10 }, PA);
  const aw = await ok('GET', '/admin/withdrawals', null, A);
  const bank = await ok('GET', `/admin/withdrawals/${aw.withdrawals[0].id}/bank`, null, A);
  assert.strictEqual(bank.account, '123456789012');
  await ok('POST', `/admin/withdrawals/${aw.withdrawals[0].id}/sent`, { utr: 'UTR12345678' }, A);
  w = await ok('GET', '/partner/wallet', null, PA);
  assert.strictEqual(w.withdrawals[0].status, 'sent');
  log('withdrawal ₹50 sent with UTR');

  // ---------------- Leave: Vijay on leave 8 Jan, owner covers
  await ok('POST', '/partner/leave', { memberId: vijay.id, from: '2027-01-08', to: '2027-01-08', coverMemberId: owner.id }, PA);
  await clock('2027-01-08T07:00:00+05:30');
  const vt8 = await ok('GET', '/partner/today', null, PV);
  assert.strictEqual(vt8.stops.length, 0);
  td = await ok('GET', '/partner/today', null, PA);
  assert.ok(td.stops.some((s) => s.customer === 'Hardik' && s.member === 'Ramesh Patel'));
  log('leave: Vijay’s stops go to Ramesh on 8 Jan');

  // ---------------- Partner B (referred by A) and a JalLink move A → B
  const PB = await login('9000000111', 'partner');
  const sb = await ok('POST', '/partner/setup', { name: 'Mahesh', businessName: 'Om Jal', agree: true, referredByPhone: '9000000102' }, PB);
  await ok('POST', '/partner/areas', { kind: 'circle', lat: 21.2, lng: 72.8, radiusKm: 3, priceNormal: 21, priceUpper: 24 }, PB);
  await ok('PUT', '/partner/settings', { slots: ['morning'], extraDeliveries: true }, PB);
  await ok('POST', `/admin/partners/${sb.partnerId}/approve`, {}, A);
  const mv = await ok('POST', '/admin/moves', { fromPartner: pid, toPartner: sb.partnerId, from: '2027-01-09', to: '2027-01-09' }, A);
  await clock('2027-01-09T07:00:00+05:30');
  const tb = await ok('GET', '/partner/today', null, PB);
  assert.ok(tb.stops.length >= 1 && tb.stops.every((s) => s.extra));
  await ok('POST', '/partner/duty', { on: true }, PB);
  const ritulB = tb.stops.find((s) => s.customer === 'Ritul');
  await deliver(ritulB, PB);
  const ta = await ok('GET', '/partner/today', null, PA);
  assert.ok(!ta.stops.some((s) => s.customer === 'Ritul'));
  log('JalLink move: Om Jal delivered Shree Water’s customer on 9 Jan, paid at the original ₹23');
  const refs = await ok('GET', '/partner/referrals', null, PA);
  assert.strictEqual(refs.referrals[0].by, 'Vijay Rathod');
  await ok('PUT', '/admin/settings', { changes: { referral_rule: { days: 1, within: 60, min_bottles: 1 } } }, A);
  await clock('2027-01-10T00:10:00+05:30'); await jobs();
  const ar = await ok('GET', '/admin/stages', null, A);
  const rf = ar.referrals.find((r) => r.status === 'qualified');
  await ok('POST', `/admin/referrals/${rf.id}/pay`, {}, A);
  w = await ok('GET', '/partner/wallet', null, PA);
  assert.ok(w.bonuses.some((b) => b.kind === 'referral_bonus' && b.amount === 250000));
  log('referral qualified and ₹2,500 paid to Shree Water (referred by team member Vijay)');

  // ---------------- Bulk order (no fee) for C2
  await clock('2027-01-10T10:00:00+05:30');
  const bq = await ok('POST', '/bulk', { bottles: 10, date: '2027-01-12', slot: 'evening', quote: true }, C2);
  assert.strictEqual(bq.bill.amount, 20000);
  const bo = await ok('POST', '/bulk', { bottles: 10, date: '2027-01-12', slot: 'evening' }, C2);
  await ok('POST', `/payments/${bo.payment.id}/confirm`, {}, C2);
  const breq = await ok('GET', '/partner/requests', null, PA);
  await ok('POST', `/partner/requests/bulk/${breq.bulk[0].id}/accept`, {}, PA);
  await clock('2027-01-12T17:00:00+05:30');
  td = await ok('GET', '/partner/today', null, PA);
  const bs = td.stops.find((s) => s.bulk);
  assert.strictEqual(bs.bottles, 10);
  await ok('POST', '/partner/duty', { on: true }, PA);
  await deliver(bs, PA);
  const c2plan = (await ok('GET', '/plan', null, C2)).plan;
  assert.ok(c2plan.left >= 13, 'bulk must not use plan bottles');
  log('bulk order: 10 bottles, no fee, plan untouched');

  // ================ 31 Dec 2026 features
  await clock('2027-01-13T10:00:00+05:30');
  // Help tickets with replies
  const tk = await ok('POST', '/support/tickets', { category: 'Delivery', message: 'Bottle was late today' }, C1);
  assert.match(tk.code, /^JL-\d{4}$/);
  await ok('POST', `/admin/tickets/${tk.id}/reply`, { message: 'Sorry. We spoke to the partner.' }, A);
  assert.strictEqual((await ok('GET', `/support/tickets/${tk.id}`, null, C1)).replies.length, 1);
  // GST bill page (signed link)
  const capd = (await ok('GET', '/payments', null, C1)).payments.find((p) => p.status === 'captured');
  const bl = await ok('GET', `/payments/${capd.id}/bill`, null, C1);
  const billPage = await fetch(BASE + bl.url);
  assert.strictEqual(billPage.status, 200); assert.ok((await billPage.text()).includes('Tax invoice'));
  assert.strictEqual((await fetch(BASE + bl.url.slice(0, -4) + 'abcd')).status, 404);
  log('help ticket replied; GST bill opens by signed link only');

  // Uploads and partner documents (private to the owner and admins)
  const png = Buffer.from('89504E470D0A1A0A' + '00'.repeat(300), 'hex').toString('base64');
  await fails('mime', 'POST', '/files', { purpose: 'document', mime: 'image/jpeg', data: png }, PA);
  const f = await ok('POST', '/files', { purpose: 'document', mime: 'image/png', data: png }, PA);
  await fails('number', 'PUT', '/partner/documents/pan', { fileId: f.id, number: 'BAD' }, PA);
  await ok('PUT', '/partner/documents/pan', { fileId: f.id, number: 'abcde1234f' }, PA);
  assert.strictEqual((await fetch(BASE + f.url)).status, 401);
  assert.strictEqual((await fetch(BASE + f.url, { headers: { authorization: 'Bearer ' + C1 } })).status, 403);
  assert.strictEqual((await fetch(BASE + f.url, { headers: { authorization: 'Bearer ' + PA } })).status, 200);
  await ok('POST', `/admin/documents/${setup.partnerId}/pan`, { decision: 'verify' }, A);
  const docs = await ok('GET', '/partner/documents', null, PA);
  assert.strictEqual(docs.done, 1); assert.strictEqual(docs.total, 7); assert.strictEqual(docs.items.find((d) => d.kind === 'pan').last4, '234F');
  log('document uploaded, private, verified (1 of 7)');

  // Ads on Home
  await fails('link', 'POST', '/admin/banners', { place: 'home_ad', title: 'Diwali offer', link: 'http://x.com' }, A);
  await ok('POST', '/admin/banners', { place: 'home_ad', title: 'Diwali offer', subtitle: '10% off at Om Sweets', link: 'https://example.com' }, A);
  assert.strictEqual((await ok('GET', '/banners?place=home_ad', null, C1)).items.length, 1);

  // Live bulk order: own partner first for 10 minutes, then nearby partners; first to accept; 4-digit code
  const lq = await ok('POST', '/bulk/live', { bottles: 3, where: 'saved', useFree: true, quote: true }, C1);
  assert.strictEqual(lq.bill.amount, 3 * 2300 - 2500); assert.strictEqual(lq.ownPartner, 'Shree Water');
  const lo = await ok('POST', '/bulk/live', { bottles: 3, where: 'saved', useFree: true }, C1);
  await ok('POST', `/payments/${lo.payment.id}/confirm`, {}, C1);
  assert.strictEqual((await ok('GET', '/partner/live', null, PA)).items[0].own, true);
  assert.strictEqual((await ok('GET', '/partner/live', null, PB)).items.length, 0);
  await clock('2027-01-13T10:11:00+05:30'); await jobs();
  assert.strictEqual((await ok('GET', '/partner/live', null, PA)).items.length, 0);
  await ok('POST', '/partner/location', { lat: 21.205, lng: 72.80 }, PB);
  assert.strictEqual((await ok('GET', '/partner/live', null, PB)).items.length, 1);
  await ok('POST', `/partner/live/${lo.bulkId}/accept`, {}, PB);
  await fails('gone', 'POST', `/partner/live/${lo.bulkId}/accept`, {}, PA);
  const track = await ok('GET', `/bulk/live/${lo.bulkId}`, null, C1);
  assert.strictEqual(track.status, 'accepted'); assert.strictEqual(track.partner.name, 'Om Jal'); assert.match(track.code, /^\d{4}$/); assert.ok(track.etaMin >= 2);
  const lstop = (await ok('GET', '/partner/today', null, PB)).stops.find((s) => s.bulk);
  await fails('code', 'POST', `/partner/deliveries/${lstop.id}/delivered`, { lat: lstop.lat, lng: lstop.lng, code: '0000' }, PB);
  await deliver(lstop, PB, { code: track.code });
  assert.strictEqual((await ok('GET', '/free-bottles', null, C1)).balance, 0, 'free bottle used on the live order');
  log('live order: own partner missed 10 min → Om Jal accepted, delivered with code; free bottle used');

  // Partner Today / Tomorrow
  await fails('closed', 'PUT', '/partner/days', { day: 'tomorrow', on: false }, PB);
  await clock('2027-01-13T13:00:00+05:30');
  const offB = await ok('PUT', '/partner/days', { day: 'tomorrow', on: false }, PB);
  assert.strictEqual(offB.state, 'off');
  assert.strictEqual((await ok('GET', '/partner/days', null, PB)).tomorrow, 'advance');
  await ok('PUT', '/partner/days', { day: 'tomorrow', on: true }, PB);
  assert.strictEqual((await ok('GET', '/partner/days', null, PB)).tomorrow, 'on');

  // Notices: explain within 24 h; first proven = warning, then ₹500 each; 2 penalties in a month = 2 days off
  const raise = async (d) => { const n = await ok('POST', '/admin/notices', { partnerId: pme.partner.code, kind: 'complaint', details: d }, A); await ok('POST', `/partner/notices/${n.id}/explain`, { explanation: 'I was late because of traffic' }, PA); return n; };
  const n1 = await ok('POST', '/admin/notices', { partnerId: pme.partner.code, kind: 'complaint', details: 'Rude to customer (call record)' }, A);
  await fails('wait', 'POST', `/admin/notices/${n1.id}/decide`, { decision: 'proven' }, A);
  await ok('POST', `/partner/notices/${n1.id}/explain`, { explanation: 'Sorry, it will not happen again' }, PA);
  await fails('closed', 'POST', `/partner/notices/${n1.id}/explain`, { explanation: 'again' }, PA);
  assert.strictEqual((await ok('POST', `/admin/notices/${n1.id}/decide`, { decision: 'proven' }, A)).status, 'warning');
  const n2 = await raise('Late twice (GPS)');
  assert.strictEqual((await ok('POST', `/admin/notices/${n2.id}/decide`, { decision: 'proven' }, A)).status, 'penalty');
  const n3 = await raise('Not delivered (customer photo)');
  const d3 = await ok('POST', `/admin/notices/${n3.id}/decide`, { decision: 'proven' }, A);
  assert.strictEqual(d3.status, 'penalty'); assert.deepStrictEqual(d3.suspended, { from: '2027-01-14', to: '2027-01-15' });
  await fails('suspended', 'PUT', '/partner/days', { day: 'tomorrow', on: true }, PA);
  const ws = await ok('GET', '/partner/wallet/summary?period=month', null, PA);
  assert.strictEqual(ws.deductions.penalty, 100000);
  const nl = await ok('GET', '/partner/notices', null, PA);
  assert.deepStrictEqual(nl.items.map((n) => n.status).sort(), ['penalty', 'penalty', 'warning']);
  // Tonight the 14 Jan stops are made and go to Om Jal for the suspension days.
  await clock('2027-01-13T20:30:00+05:30'); await jobs(); await jobs();
  const pb14 = await ok('GET', '/partner/today?date=2027-01-14', null, PB);
  assert.ok(pb14.stops.some((s) => s.customer === 'Ritul' && s.extra), 'Ritul served by Om Jal while Shree Water is suspended');
  log('notice: warning, ₹500, ₹500 → 2 days suspended; customers covered by Om Jal');

  // Business Contact: free listing, JalLink approves, others find, rate and report
  const bizPhoto = await ok('POST', '/files', { purpose: 'business', mime: 'image/png', data: png }, C2);
  await fails('consent', 'POST', '/biz', { name: 'Priya Beauty', category: 'salon' }, C2);
  const bz = await ok('POST', '/biz', { name: 'Priya Beauty Parlour', category: 'salon', area: 'Adajan', address: 'Shop 4, Om Residency', lat: 21.2005, lng: 72.8005, phone: '9000000202',
    hours: { 1: ['10:00', '20:00'], 2: ['10:00', '20:00'], 3: ['10:00', '20:00'], 4: ['10:00', '20:00'], 5: ['10:00', '20:00'], 6: ['10:00', '20:00'], 7: null }, photoId: bizPhoto.id, consent: true }, C2);
  assert.strictEqual((await ok('GET', '/biz?category=salon', null, C1)).items.length, 0, 'hidden until approved');
  await ok('POST', `/admin/listings/${bz.id}`, { decision: 'approve' }, A);
  const found = await ok('GET', '/biz?q=priya&lat=21.201&lng=72.801', null, C1);
  assert.strictEqual(found.items.length, 1); assert.strictEqual(found.items[0].open, false); // 8:30 PM, closes at 8 assert.ok(found.items[0].distanceKm < 1);
  assert.strictEqual((await fetch(BASE + found.items[0].photo)).status, 200, 'business photos are public');
  await fails('own', 'POST', `/biz/${bz.id}/rate`, { stars: 5 }, C2);
  await ok('POST', `/biz/${bz.id}/rate`, { stars: 4 }, C1);
  await ok('POST', `/biz/${bz.id}/rate`, { stars: 5 }, C1); // changes, not adds
  const one = await ok('GET', `/biz/${bz.id}`, null, C1);
  assert.strictEqual(one.rating, 5); assert.strictEqual(one.ratings, 1); assert.strictEqual(one.myStars, 5);
  await ok('POST', `/biz/${bz.id}/report`, { reason: 'wrong_number' }, C1);
  const bh = await ok('GET', '/biz/home', null, C1);
  assert.strictEqual(bh.categories.length, 8); assert.strictEqual(bh.categories.find((c) => c.code === 'salon').n, 1);
  log('Business Contact: listed, approved, found nearby (closed after 8 PM), rated, reported');

  // New phone number by OTP to the new number
  await fails('taken', 'POST', '/me/phone/otp', { phone: '9000000201' }, C9);
  await ok('POST', '/me/phone/otp', { phone: '9000000298' }, C9);
  await fails('wrong_code', 'POST', '/me/phone/verify', { phone: '9000000298', code: '1111' }, C9);
  assert.strictEqual((await ok('POST', '/me/phone/verify', { phone: '9000000298', code: '1234' }, C9)).phone, '+919000000298');
  await ok('PUT', '/me/lang', { lang: 'hi' }, C1);
  await ok('PUT', '/me/autopay', { on: true, useFree: true }, C1);
  me1 = await ok('GET', '/me', null, C1);
  assert.strictEqual(me1.lang, 'hi'); assert.strictEqual(me1.autopay.on, true);
  log('phone changed by OTP; language and Autopay saved');
  // ---------------- Address: moving with a plan; no partner at the new place → JalLink assigns one
  await fails('area', 'PUT', '/me/address', { lat: 21.25, lng: 72.85, flat: 'X' }, C1);
  const mvd = await ok('PUT', '/me/address', { lat: 21.25, lng: 72.85, flat: 'X-1', area: 'Vesu', pincode: '395007' }, C1);
  assert.strictEqual(mvd.moved.pending, true);
  await ok('PUT', '/me/address', { flat: 'B-204', landmark: 'Near Star Bazaar' }, C1);

  // ---------------- Stop and delete
  await ok('POST', '/plan/stop', {}, C3);
  await ok('POST', '/me/delete/otp', {}, C2);
  await fails('wrong_code', 'POST', '/me/delete', { code: '0000' }, C2);
  await ok('POST', '/me/delete', { code: '1234' }, C2);
  await fails('unauthorized', 'GET', '/me', null, C2);
  const audit = await ok('GET', '/admin/audit', null, A);
  assert.ok(audit.log.length >= 8);
  const today = await ok('GET', '/admin/today', null, A);
  assert.ok(today.partners.approved === 2);
  log('stop renewal, delete account, admin audit log');

  // Razorpay webhook: signed body only
  const hook = async (obj, sig) => { const raw = JSON.stringify(obj); const r = await fetch(BASE + '/webhooks/razorpay', { method: 'POST', headers: { 'content-type': 'application/json', 'x-razorpay-signature': sig ?? require('crypto').createHmac('sha256', 'whsec_test').update(raw).digest('hex') }, body: raw }); return { http: r.status, ...(await r.json()) }; };
  assert.strictEqual((await hook({ event: 'payment.authorized' }, 'bad')).http, 400);
  assert.strictEqual((await hook({ event: 'payment.captured', payload: {} })).ignored, 'payment.captured');
  assert.strictEqual((await hook({ event: 'payment.authorized', payload: { payment: { entity: { order_id: 'order_none', amount: 100, currency: 'INR' } } } })).skipped, true);
  log('Razorpay webhook: signature checked, unknown orders skipped');

  console.log('E2E OK');
  srv.kill(); process.exit(0);
})().catch((e) => { console.error('E2E FAILED:', e.message); if (srv) srv.kill(); process.exit(1); });
