// End-to-end test of plans v2 from an EMPTY database. Every amount is checked in paise.
// Covers the cases in the "JalLink plans, discounts and referrals" doc:
// zones on the map, normal vs upper-floor price, ₹10 fee + 3% commission, jar deposit, referral (₹50 welcome, ₹100 reward),
// coupon, supplier offer, AutoPay renewal with credit (₹510), cancel refund (₹333 + ₹67 credit), monthly bill, leave at door,
// waitlist, price change, zone removal, account deletion.
// Run: ALLOW_DEV_TICK=1 DATABASE_URL=... PORT=8099 node src/server.js &   then   DATABASE_URL=... node test/e2e.test.js
const { Pool } = require('../src/pg');
const B = process.env.API || 'http://127.0.0.1:8099';
const db = new Pool(process.env.DATABASE_URL, 1);
async function call(m, p, body, tok) {
  const r = await fetch(B + p, { method: m, headers: { 'content-type': 'application/json', ...(tok ? { authorization: 'Bearer ' + tok } : {}) }, body: body ? JSON.stringify(body) : undefined });
  const text = await r.text(); let j; try { j = JSON.parse(text); } catch { j = { html: text }; }
  if (r.status >= 400) { const e = new Error(`${m} ${p} -> ${r.status} ${text.slice(0, 300)}`); e.status = r.status; e.body = j; throw e; }
  return j;
}
const fails = async (fn, code) => { try { await fn(); } catch (e) { return !code || (e.body && e.body.error === code) ? e : (() => { throw e; })(); } throw new Error('expected failure ' + code); };
const ok = (c, m) => { if (!c) throw new Error('ASSERT ' + m); console.log('  ✓', m); };
const eq = (a, b, m) => ok(a === b, `${m} (${a}${a === b ? '' : ' ≠ ' + b})`);
const login = async (phone, role) => { await call('POST', '/auth/otp', { phone, role }); return call('POST', '/auth/verify', { phone, code: '1234', role }); };
const today = () => new Date(Date.now() + 5.5 * 3600e3).toISOString().slice(0, 10);
const startToday = async (uid) => { // demo: the first delivery is tomorrow; move it to today
  await db.query(`UPDATE subscriptions SET starts_on = $2 WHERE user_id = $1 AND status = 'active'`, [uid, today()]);
  await db.query(`UPDATE schedules SET effective_from = $2 WHERE subscription_id IN (SELECT id FROM subscriptions WHERE user_id = $1 AND status = 'active')`, [uid, today()]);
};
const codeFor = async (tok) => (await call('GET', '/me/delivery-code', null, tok)).code;
const stopOf = (ps, name) => ps.stops.find((s) => s.customer === name && s.status === 'pending');
// Bhavnagar test points
const P = { kaliyabid: [21.7570, 72.1300], sardarnagar: [21.7450, 72.1450], chitra: [21.7800, 72.1100], subhash: [21.8000, 72.2000],
  priya: [21.7455, 72.1460], arjun: [21.7575, 72.1305], ravi: [21.7568, 72.1296], kiran: [21.7452, 72.1462] };
const addr = (name, pt, extra = {}) => ({ name, line1: 'Flat 1', society: name + ' Residency', area: 'Test area', city: 'Bhavnagar', lat: pt[0], lng: pt[1], ...extra });

(async () => {
  const counts = await db.one(`SELECT (SELECT count(*) FROM users)::int u, (SELECT count(*) FROM partners)::int p, (SELECT value FROM settings WHERE key = 'platform_fee_paise') fee`);
  ok(counts.u === 0 && counts.p === 0, 'database starts empty');
  eq(Number(counts.fee), 1000, 'setting: JalLink fee ₹10');

  // ---- 1. Neha: outside every zone -> waitlist
  const neha = await login('9000000005', 'customer');
  await fails(() => call('POST', '/me/address', { line1: 'Flat 2', area: 'Subhashnagar', city: 'Bhavnagar' }, neha.token), 'pin_required'); ok(true, 'address needs a map pin');
  await call('POST', '/me/address', addr('Neha', P.subhash), neha.token);
  let list = await call('GET', '/partners', null, neha.token); ok(!list.served, 'no supplier covers Neha');
  await call('POST', '/waitlist', {}, neha.token); ok(true, 'Neha joined the waitlist');

  // ---- 2. Suppliers sign up with zones and prices
  const sh = await login('9000000101', 'partner'); ok(sh.needsSetup, 'Shree must set up');
  await fails(() => call('POST', '/partner/register', { name: 'Ramesh', areas: [{ name: 'A1', lat: P.kaliyabid[0], lng: P.kaliyabid[1], radiusKm: 1.5, priceNormal: 15, pricePremium: 12 }] }, sh.token), 'price');
  ok(true, 'upper-floor price below normal is rejected');
  let reg = await call('POST', '/partner/register', { name: 'Ramesh', businessName: 'Shree Water', jarDeposit: 150, slots: ['07:00-09:00'],
    areas: [{ name: 'A1 Kaliyabid', lat: P.kaliyabid[0], lng: P.kaliyabid[1], radiusKm: 1.5, priceNormal: 15, pricePremium: 17 },
      { name: 'A2 Sardarnagar', lat: P.sardarnagar[0], lng: P.sardarnagar[1], radiusKm: 1.5, priceNormal: 20, pricePremium: 23 },
      { name: 'A3 Chitra', lat: P.chitra[0], lng: P.chitra[1], radiusKm: 1, priceNormal: 25, pricePremium: 28 }],
    bank: { holder: 'Ramesh', name: 'SBI', accountLast4: '4321', ifsc: 'SBIN0001234' } }, sh.token);
  const shT = reg.token; let ps = reg.state;
  eq(ps.areas.length, 3, 'Shree has 3 zones'); eq(ps.partner.jarDeposit, 15000, 'Shree jar deposit ₹150');
  const aq = await login('9000000201', 'partner');
  reg = await call('POST', '/partner/register', { name: 'Mehul', businessName: 'Aqua Fresh', jarDeposit: 0,
    areas: [{ name: 'Sardarnagar', lat: P.sardarnagar[0] + 0.001, lng: P.sardarnagar[1] + 0.002, radiusKm: 1, priceNormal: 18, pricePremium: 21 }] }, aq.token);
  const aqT = reg.token;
  ps = await call('POST', '/partner/offers', { kind: 'percent', value: 5, minJars: 60 }, aqT); eq(ps.offers.length, 1, 'Aqua Fresh offer: 5% on 60+ jars');
  ps = await call('POST', '/partner/riders', { name: 'Vijay', phone: '9000000102' }, shT);
  const vj = await login('9000000102', 'partner'); eq(vj.memberRole, 'rider', 'rider Vijay joins Shree');
  ps = await call('GET', '/partner/me', null, shT); const vijay = ps.riders.find((r) => r.name === 'Vijay');

  // ---- 3. Matching by pin
  const priya = await login('9000000001', 'customer');
  await call('POST', '/me/address', addr('Priya', P.priya), priya.token);
  list = await call('GET', '/partners', null, priya.token);
  ok(list.partners.length === 2, 'Priya is inside 2 zones and sees 2 suppliers');
  eq(list.partners[0].name, 'Aqua Fresh', 'cheapest first'); eq(list.partners[0].price, 1800, 'Aqua Fresh ₹18'); eq(list.partners[1].price, 2000, 'Shree ₹20 (A2)');
  const shree = list.partners[1];
  const arjun = await login('9000000002', 'customer'); await call('POST', '/me/address', addr('Arjun', P.arjun), arjun.token);
  list = await call('GET', '/partners', null, arjun.token); ok(list.partners.length === 1 && list.partners[0].price === 1500, 'Arjun sees only Shree at ₹15 (A1)');

  // ---- 4. Priya: C1 example, 30 jars × ₹20 + ₹10 fee (+ ₹150 deposit, first plan only)
  let q = await call('POST', '/checkout/quote', { partnerId: shree.id, kind: 'daily' }, priya.token);
  eq(q.subtotal, 60000, 'plan price ₹600'); eq(q.platformFee, 1000, 'JalLink fee ₹10'); eq(q.deposit, 15000, 'jar deposit ₹150');
  eq(q.total - q.deposit, 61000, 'C1 pays ₹610 for the plan'); eq(q.total, 76000, 'first payment ₹760 with deposit');
  let me = await call('POST', '/orders', { partnerId: shree.id, kind: 'daily', expectTotal: 76000 }, priya.token);
  eq(me.connection.status, 'requested', 'request sent to Shree');

  // ---- 5. Referral: Ravi uses Priya's code -> ₹50 off his first plan
  const ravi = await login('9000000003', 'customer');
  await call('POST', '/me/address', addr('Ravi', P.ravi), ravi.token);
  await fails(() => call('POST', '/me/referral', { code: 'JAL-NOPE00' }, ravi.token), 'invalid_code'); ok(true, 'wrong code rejected');
  me = await call('POST', '/me/referral', { code: me.referral.code }, ravi.token);
  ok(me.referral.invitedBy && me.referral.invitedBy.welcomeAvailable, 'Ravi invited by Priya, welcome offer available');
  q = await call('POST', '/checkout/quote', { partnerId: shree.id, kind: 'daily' }, ravi.token);
  eq(q.subtotal, 45000, 'Ravi plan 30 × ₹15'); eq(q.jallinkDiscount, 5000, 'welcome ₹50'); eq(q.discountKind, 'welcome', 'discount is the welcome offer');
  eq(q.total, 45000 - 5000 + 1000 + 15000, 'Ravi pays ₹560 incl. deposit');
  await call('POST', '/orders', { partnerId: shree.id, kind: 'daily' }, ravi.token);

  // ---- 6. Shree accepts both
  ps = await call('GET', '/partner/me', null, shT);
  eq(ps.requests.length, 2, 'Shree sees 2 requests');
  ok(ps.requests.every((r) => r.kind === 'daily' && r.planJars === 30), 'requests show plan kind and jars');
  for (const r of ps.requests) ps = await call('POST', `/partner/requests/${r.id}/accept`, { memberId: vijay.id }, shT);
  const uid = async (ph) => (await db.one('SELECT id FROM users WHERE phone = $1', ['+91' + ph])).id;
  const priyaId = await uid('9000000001'), raviId = await uid('9000000003');
  await startToday(priyaId); await startToday(raviId);
  ps = await call('GET', '/partner/me', null, shT);
  eq(ps.stops.filter((s) => s.status === 'pending').length, 2, 'two deliveries today');
  const jh = await db.one('SELECT jars, deposit_paid FROM jar_holdings WHERE user_id = $1', [priyaId]);
  ok(jh.jars === 1 && Number(jh.deposit_paid) === 15000, 'Priya holds 1 jar, ₹150 deposit');

  // ---- 7. Deliveries: wrong code, photo without leave-at-door, then correct code
  const rs = stopOf(ps, 'Ravi');
  await fails(() => call('POST', `/partner/deliveries/${rs.id}/deliver`, { code: '0000' }, shT), 'wrong_code'); ok(true, 'wrong code rejected');
  await fails(() => call('POST', `/partner/deliveries/${rs.id}/deliver`, {}, shT), 'proof_required'); ok(true, 'no proof rejected');
  await fails(() => call('POST', `/partner/deliveries/${rs.id}/deliver`, { photo: 'data:image/jpeg;base64,' + 'A'.repeat(400) }, shT), 'code_required'); ok(true, 'photo only allowed for leave-at-door');
  ps = await call('POST', `/partner/deliveries/${rs.id}/deliver`, { code: await codeFor(ravi.token) }, shT);
  const raviEarn = await db.one(`SELECT amount FROM partner_ledger l JOIN deliveries d ON d.id = l.delivery_id WHERE d.user_id = $1`, [raviId]);
  eq(Number(raviEarn.amount), 1455, 'Shree earns ₹15 − 3% = ₹14.55 for Ravi’s jar');
  me = await call('GET', '/me', null, priya.token);
  eq(me.credit.available, 10000, 'Priya got ₹100 referral credit after Ravi’s first delivery');
  ok(me.referral.friends[0].status === 'rewarded', 'referral shows rewarded');

  // Priya chooses leave-at-door: photo proof works
  await call('POST', '/me/address', addr('Priya', P.priya, { leaveAtDoor: true }), priya.token);
  ps = await call('GET', '/partner/me', null, shT);
  const pstop = stopOf(ps, 'Priya'); ok(pstop.leaveAtDoor, 'rider sees "leave at door"');
  const jpeg = 'data:image/jpeg;base64,' + Buffer.alloc(600, 7).toString('base64');
  ps = await call('POST', `/partner/deliveries/${pstop.id}/deliver`, { photo: jpeg }, shT);
  const hist = await call('GET', '/me/history', null, priya.token);
  const left = hist.deliveries.find((d) => d.status === 'delivered');
  ok(left && left.leftAtDoor && left.hasPhoto, 'Priya sees the delivery left at door with a photo');
  ok((await call('GET', `/me/deliveries/${left.id}/photo`, null, priya.token)).photo.startsWith('data:image/jpeg'), 'photo opens');
  const priyaEarn = await db.one(`SELECT amount FROM partner_ledger l JOIN deliveries d ON d.id = l.delivery_id WHERE d.user_id = $1`, [priyaId]);
  eq(Number(priyaEarn.amount), 1940, 'Shree earns ₹20 − 3% = ₹19.40 per jar (₹582 for 30)');

  // ---- 8. AutoPay renewal: month 2 = ₹600 + ₹10 − ₹100 credit = ₹510
  me = await call('POST', '/me/autopay', { on: true, max: 2000 }, priya.token); ok(me.autopay.on && me.autopay.max === 200000, 'AutoPay on, limit ₹2,000');
  await db.query(`UPDATE subscriptions SET jars_used = 26 WHERE user_id = $1 AND status = 'active'`, [priyaId]);
  await db.query(`UPDATE deliveries SET delivery_date = delivery_date - 1 WHERE user_id = $1 AND delivery_date = $2`, [priyaId, today()]);
  ps = await call('GET', '/partner/me', null, shT);
  ps = await call('POST', `/partner/deliveries/${stopOf(ps, 'Priya').id}/deliver`, { code: await codeFor(priya.token) }, shT);
  me = await call('GET', '/me', null, priya.token);
  ok(me.autopay.nextCharge, 'renewal notice created at 3 jars left');
  eq(me.autopay.nextCharge.amount, 51000, 'notice says ₹510 (credit applied before the notice)');
  eq(me.credit.available, 0, 'credit reserved for this charge');
  await call('POST', '/dev/tick', { hours: 23 }, null); me = await call('GET', '/me', null, priya.token); ok(me.autopay.nextCharge && !me.nextPlan, 'not charged before 24 hours');
  await call('POST', '/dev/tick', { hours: 25 }, null); me = await call('GET', '/me', null, priya.token);
  ok(me.nextPlan && me.nextPlan.jars === 30 && me.nextPlan.pricePaid === 51000, 'AutoPay paid ₹510, next 30 jars queued');
  const ap = await db.one(`SELECT total, credit_used, platform_fee, via_autopay FROM orders WHERE user_id = $1 ORDER BY created_at DESC LIMIT 1`, [priyaId]);
  ok(Number(ap.total) === 51000 && Number(ap.credit_used) === 10000 && ap.via_autopay, 'order: ₹510, ₹100 credit used, via AutoPay');

  // finish month 1 -> month 2 plan starts
  await db.query(`UPDATE subscriptions SET jars_used = 29 WHERE user_id = $1 AND status = 'active'`, [priyaId]);
  await db.query(`UPDATE deliveries SET delivery_date = delivery_date - 2 WHERE user_id = $1 AND delivery_date = $2`, [priyaId, today()]);
  ps = await call('GET', '/partner/me', null, shT);
  ps = await call('POST', `/partner/deliveries/${stopOf(ps, 'Priya').id}/deliver`, { code: await codeFor(priya.token) }, shT);
  me = await call('GET', '/me', null, priya.token);
  ok(me.subscription && me.subscription.jarsLeft === 30 && me.subscription.pricePaid === 51000 && !me.nextPlan, 'month 1 finished, month 2 plan (₹510) active');

  // ---- 9. Cancel after 10 jars: ₹333 back to UPI + ₹67 back as credit
  await db.query(`UPDATE subscriptions SET jars_used = 10 WHERE user_id = $1 AND status = 'active'`, [priyaId]);
  me = await call('POST', '/me/cancel-plan', { reason: 'moving' }, priya.token);
  eq(me.refund.cash, 33333, 'refund 20/30 of ₹500 = ₹333.33'); eq(me.refund.credit, 6667, 'credit back 20/30 of ₹100 = ₹66.67');
  eq(me.credit.available, 6667, 'credit available again'); ok(!me.subscription, 'no active plan');
  ps = await call('GET', '/partner/me', null, shT);
  const pc = ps.customers.find((c) => c.name === 'Priya'); ok(pc && pc.returnRequested && pc.jarsAtHome === 1, 'Shree is asked to collect Priya’s jar');
  ps = await call('POST', '/partner/jars-returned', { customerId: priyaId, jars: 1 }, shT); eq(ps.depositRefund.refunded, 15000, 'deposit ₹150 refunded when the jar is collected');

  // ---- 10. Coupon + supplier offer + upper floor (Kiran with Aqua Fresh)
  const kiran = await login('9000000004', 'customer');
  await call('POST', '/me/address', addr('Kiran', P.kiran, { floor: 3, hasLift: true }), kiran.token);
  list = await call('GET', '/partners', null, kiran.token); eq(list.tier, 'standard', 'floor 3 with a lift pays the normal price');
  await call('POST', '/me/address', addr('Kiran', P.kiran, { floor: 3, hasLift: false }), kiran.token);
  list = await call('GET', '/partners', null, kiran.token); eq(list.tier, 'premium', 'floor 3 without a lift pays the upper-floor price');
  const aqua = list.partners.find((p) => p.name === 'Aqua Fresh'); eq(aqua.price, 2100, 'Aqua Fresh upper floor ₹21');
  await fails(() => call('POST', '/checkout/quote', { partnerId: aqua.id, kind: 'daily', coupon: 'NOPE' }, kiran.token), 'coupon'); ok(true, 'unknown coupon rejected');
  q = await call('POST', '/checkout/quote', { partnerId: aqua.id, kind: 'daily', jarsPerDelivery: 2, coupon: 'WELCOME50' }, kiran.token);
  eq(q.subtotal, 126000, '60 jars × ₹21'); eq(q.supplierOffer, 6300, 'supplier 5% off = ₹63'); eq(q.jallinkDiscount, 5000, 'coupon ₹50');
  eq(q.total, 126000 - 6300 - 5000 + 1000, 'Kiran pays ₹1,157');
  await call('POST', '/orders', { partnerId: aqua.id, kind: 'daily', jarsPerDelivery: 2, coupon: 'WELCOME50' }, kiran.token);
  await fails(() => call('POST', '/checkout/quote', { partnerId: aqua.id, kind: 'pack', packSize: 10, coupon: 'WELCOME50' }, kiran.token), 'coupon'); ok(true, 'coupon only once');
  const ksub = await db.one(`SELECT supplier_net_per_jar FROM subscriptions WHERE user_id = (SELECT id FROM users WHERE phone = '+919000000004')`);
  eq(Number(ksub.supplier_net_per_jar), 1935.15, 'Aqua earns (₹1,260 − ₹63)/60 = ₹19.95 − 3% = ₹19.35 per jar (coupon paid by JalLink)');

  // ---- 11. Monthly bill (Arjun): only the deposit now, the bill after the month
  await fails(() => call('POST', '/orders', { partnerId: shree.id, kind: 'monthly_bill' }, arjun.token), 'autopay_required'); ok(true, 'monthly bill needs AutoPay');
  me = await call('POST', '/orders', { partnerId: shree.id, kind: 'monthly_bill', autopay: true }, arjun.token);
  const arjunId = await uid('9000000002');
  eq(Number((await db.one('SELECT total FROM orders WHERE user_id = $1', [arjunId])).total), 15000, 'monthly bill: pay only the ₹150 deposit now');
  ps = await call('GET', '/partner/me', null, shT);
  ps = await call('POST', `/partner/requests/${ps.requests[0].id}/accept`, { memberId: vijay.id }, shT);
  await startToday(arjunId); ps = await call('GET', '/partner/me', null, shT);
  ps = await call('POST', `/partner/deliveries/${stopOf(ps, 'Arjun').id}/deliver`, { code: await codeFor(arjun.token) }, shT);
  await call('POST', '/dev/tick', { closeMonth: true }, null);
  me = await call('GET', '/me', null, arjun.token);
  ok(me.bills.length === 1 && me.bills[0].jars === 1 && me.bills[0].amount === 2500, 'bill: 1 jar × ₹15 + ₹10 fee = ₹25');
  eq(me.autopay.nextCharge.amount, 2500, 'AutoPay notice for the bill');
  await call('POST', '/dev/tick', { hours: 25 }, null); me = await call('GET', '/me', null, arjun.token);
  eq(me.bills[0].status, 'paid', 'bill paid by AutoPay');

  // ---- 12. Price change, waitlist, zone removal
  ps = await call('GET', '/partner/me', null, shT);
  const a1 = ps.areas.find((a) => a.name === 'A1 Kaliyabid');
  ps = await call('POST', `/partner/areas/${a1.id}/update`, { priceNormal: 16 }, shT);
  eq(ps.areas.find((a) => a.id === a1.id).priceNormal, 1600, 'A1 price changed to ₹16 for new plans');
  ok((await call('GET', '/notifications', null, arjun.token)).some((n) => /changed the price/.test(n.title)), 'Arjun told about the new price');
  ps = await call('POST', '/partner/areas', { name: 'Subhashnagar', lat: P.subhash[0], lng: P.subhash[1], radiusKm: 1, priceNormal: 22, pricePremium: 25 }, aqT);
  ok((await call('GET', '/notifications', null, neha.token)).some((n) => /now delivers to you/.test(n.title)), 'Neha told: a supplier now delivers to her');
  await call('POST', '/orders', { partnerId: ps.partner.id, kind: 'pack', packSize: 10 }, neha.token);
  const sub = ps.areas.find((a) => a.name === 'Subhashnagar');
  ps = await call('POST', `/partner/areas/${sub.id}/remove`, {}, aqT); ok(!ps.requests.some((r) => r.customer === 'Neha' || r.name === 'Neha'), 'removing a zone declines its waiting requests');
  me = await call('GET', '/me', null, neha.token); eq(me.connection.status, 'declined', 'Neha’s request declined and released');

  // ---- 13. Pages and account deletion
  ok(/privacy policy/i.test((await call('GET', '/privacy')).html), 'privacy page'); ok(/Delete your JalLink account/.test((await call('GET', '/delete-account')).html), 'delete-account page');
  await fails(() => call('POST', '/partner/delete', { confirm: 'DELETE' }, shT), 'active_customers'); ok(true, 'supplier with customers cannot delete');
  const del = await call('POST', '/me/delete', { confirm: 'DELETE' }, neha.token); ok(del.deleted, 'Neha deleted her account');
  await fails(() => call('GET', '/me', null, neha.token)); ok(true, 'old login no longer works');
  const again = await login('9000000005', 'customer'); ok(again.isNew, 'same number can sign up fresh');

  console.log('\nALL GOOD');
  await db.end(); process.exit(0);
})().catch(async (e) => { console.error('\nFAILED:', e.message); await db.end(); process.exit(1); });
