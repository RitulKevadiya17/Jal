// End-to-end test from an EMPTY database (after 006_clean_start):
// customer finds nobody -> waitlist -> partner signs up -> customer is told -> connects -> partner accepts with a rider
// -> rider delivers with the customer's code -> earnings in processing.
// Run: DATABASE_URL=... PORT=8099 node src/server.js &  then  DATABASE_URL=... node test/e2e.test.js
const { Pool } = require('../src/pg');
const B = process.env.API || 'http://127.0.0.1:8099';
const db = new Pool(process.env.DATABASE_URL, 1);
async function call(m, p, body, tok) {
  const r = await fetch(B + p, { method: m, headers: { 'content-type': 'application/json', ...(tok ? { authorization: 'Bearer ' + tok } : {}) }, body: body ? JSON.stringify(body) : undefined });
  const j = await r.json();
  if (r.status >= 400) { const e = new Error(`${m} ${p} -> ${r.status} ${JSON.stringify(j)}`); e.status = r.status; e.body = j; throw e; }
  return j;
}
const ok = (c, m) => { if (!c) throw new Error('ASSERT ' + m); console.log('  ✓', m); };
const login = async (phone, role) => { await call('POST', '/auth/otp', { phone, role }); return call('POST', '/auth/verify', { phone, code: '1234', role }); };

(async () => {
  const counts = await db.one(`SELECT (SELECT count(*) FROM users)::int u, (SELECT count(*) FROM partners)::int p, (SELECT count(*) FROM plan_catalog)::int pl, (SELECT count(*) FROM business_categories)::int bc`);
  ok(counts.u === 0 && counts.p === 0, 'database starts empty (no demo users/partners)');
  ok(counts.pl === 3 && counts.bc > 0, 'settings kept: 3 plans, business categories');

  // 1. New customer: nobody delivers here yet
  const c = await login('9000000001', 'customer'); ok(c.isNew, 'new customer');
  let err; try { await call('POST', '/me/address', { line1: 'Flat 7', line2: 'Adajan', city: 'Surat', pincode: '12' }, c.token); } catch (e) { err = e; } ok(err && err.body.error === 'pincode', 'bad pincode rejected');
  let me = await call('POST', '/me/address', { name: 'Riya Shah', line1: 'Flat 7, Om Residency', line2: 'Waghawadi Road', city: 'Bhavnagar', pincode: '364002', floor: 1 }, c.token);
  ok(me.address && me.user.name === 'Riya Shah' && me.address.area === 'Waghawadi Road, Bhavnagar 364002', 'address + name saved: ' + me.address.area);
  ok((await call('GET', '/areas', null, c.token)).length === 0, 'no served areas yet');
  let list = await call('GET', '/partners', null, c.token); ok(!list.served && list.partners.length === 0, 'no partner serves this area yet');
  await call('POST', '/waitlist', {}, c.token); ok(true, 'customer joined waitlist');

  // 2. New delivery partner signs up
  const o = await login('9000000101', 'partner'); ok(o.needsSetup && o.isNew, 'new partner must set up business');
  err = null; try { await call('GET', '/partner/me', null, o.token); } catch (e) { err = e; } ok(err && err.status === 409, 'partner screens blocked until setup');
  const setup = await call('GET', '/partner/setup', null, o.token); ok(setup.plans.length === 3, 'setup form gets plans + suggested prices');
  const reg = await call('POST', '/partner/register', {
    name: 'Mahesh Bhatt', businessName: 'Mahesh Water Supply', areas: [{ name: 'Waghawadi Road', city: 'Bhavnagar', pincode: '364002' }, { name: 'Kalanala', city: 'Bhavnagar', pincode: '364001' }],
    prices: { standard: { 11: 320, 18: 500, 27: 730 }, premium: { 11: 370, 18: 580, 27: 850 } },
    slots: ['07:00-09:00', '17:00-19:00'], vehicleModel: 'Tata Ace', vehicleNo: 'GJ04 AB 1234', waterSource: 'Own RO plant',
    bank: { holder: 'Mahesh Bhatt', name: 'SBI', accountLast4: '4321', ifsc: 'SBIN0001234' },
  }, o.token);
  const ot = reg.token; let ps = reg.state;
  ok(ps.isOwner && ps.partner.name === 'Mahesh Water Supply' && ps.riders.length === 1, 'partner registered, owner on Route 1');
  ok(ps.areas.length === 2 && ps.areas[0].pincodes[0] === '364002', 'two delivery areas saved');
  const served = await call('GET', '/areas', null, c.token); ok(served.length === 2 && served.every((a) => a.city === 'Bhavnagar'), 'served areas list: ' + served.map((a) => `${a.name} ${a.pincode}`).join(', '));
  try { await call('POST', '/partner/register', { name: 'X', areas: [{ name: 'Y', city: 'Z', pincode: '364002' }] }, ot); err = null; } catch (e) { err = e; } ok(err, 'cannot register twice');

  me = await call('GET', '/me', null, c.token); ok(me.unread >= 1, 'waitlisted customer notified');
  const notes = await call('GET', '/notifications', null, c.token); ok(notes.some((n) => /now serves your area/.test(n.title)), 'notification: partner now serves your area');

  // 3. Owner adds a rider; rider logs in with that number
  ps = await call('POST', '/partner/riders', { name: 'Vijay Rathod', phone: '9000000102', vehicleNo: 'GJ04 CD 5678' }, ot);
  ok(ps.invites.length === 1 && ps.invites[0].name === 'Vijay Rathod', 'rider invited');
  const r = await login('9000000102', 'partner'); ok(!r.needsSetup && r.memberRole === 'rider', 'rider joins team on first login');
  ps = await call('GET', '/partner/me', null, ot); ok(ps.riders.length === 2 && ps.invites.length === 0, 'owner sees 2 team members');
  const vijay = ps.riders.find((x) => x.name === 'Vijay Rathod'); ok(vijay && vijay.route === 'Route 2', 'rider got Route 2');

  // 4. Customer finds the partner and buys a plan (demo payment)
  list = await call('GET', '/partners', null, c.token); ok(list.served && list.partners.length === 1 && list.partners[0].name === 'Mahesh Water Supply', 'customer now finds Mahesh');
  ok(list.partners[0].area === 'Waghawadi Road, Bhavnagar', 'shows the matching area: ' + list.partners[0].area);
  const far = await call('GET', '/partners?pincode=364240', null, c.token); ok(!far.served, 'other pincode (Sihor) not served');
  const pd = await call('GET', '/partners/' + list.partners[0].id, null, c.token);
  const plan = pd.plans.standard.find((x) => x.jars === 18); ok(plan.price === 50000, 'partner price used: 18 bottles ₹500');
  me = await call('POST', '/orders', { partnerId: list.partners[0].id, planId: plan.id, tier: 'standard', mode: 'instant', useCredit: false }, c.token);
  ok(me.connection.status === 'requested', 'request sent, payment held ₹' + me.connection.amountHeld / 100);
  me = await call('PUT', '/me/schedule', { frequency: 'daily', jarsPerDelivery: 1, slot: '7–9 AM' }, c.token); ok(me.schedule.frequency === 'daily', 'schedule set');

  // 5. Owner accepts and assigns the rider
  ps = await call('GET', '/partner/me', null, ot); ok(ps.requests.length === 1 && ps.requests[0].customer === 'Riya Shah', 'owner sees request from Riya');
  ps = await call('POST', `/partner/requests/${ps.requests[0].id}/accept`, { memberId: vijay.id }, ot); ok(ps.requests.length === 0 && ps.starting.length === 1, 'accepted, starting soon');
  me = await call('GET', '/me', null, c.token); ok(me.connection.status === 'accepted' && me.subscription.status === 'active' && me.connection.rider === 'Vijay Rathod', 'customer: accepted, rider Vijay');

  // 6. Move the first delivery to today (test only), rider delivers with the customer's code
  const today = new Date(Date.now() + 5.5 * 3600e3).toISOString().slice(0, 10);
  await db.query(`UPDATE subscriptions SET starts_on = $2 WHERE user_id = (SELECT id FROM users WHERE phone = $1)`, ['+919000000001', today]);
  await db.query(`UPDATE schedules SET effective_from = $2 WHERE subscription_id IN (SELECT s.id FROM subscriptions s JOIN users u ON u.id = s.user_id WHERE u.phone = $1)`, ['+919000000001', today]);
  let rs = await call('GET', '/partner/me', null, r.token); ok(rs.stops.length === 1 && rs.stops[0].customer === 'Riya Shah' && rs.stops[0].isNew, 'rider sees Riya as first-delivery stop');
  const code = await call('GET', '/me/delivery-code', null, c.token); ok(/^\d{4}$/.test(code.code), 'customer has handover code');
  try { await call('POST', `/partner/deliveries/${rs.stops[0].id}/deliver`, { code: '0000' === code.code ? '1111' : '0000' }, r.token); err = null; } catch (e) { err = e; } ok(err, 'wrong code rejected');
  rs = await call('POST', `/partner/deliveries/${rs.stops[0].id}/deliver`, { code: code.code }, r.token); ok(rs.stops[0].status === 'processing', 'delivered with code');
  me = await call('GET', '/me', null, c.token); ok(me.subscription.jarsUsed === 1, 'customer bottles used 1/18');
  ps = await call('GET', '/partner/me', null, ot); ok(ps.wallet.processing === 2200, 'owner wallet: ₹22 processing');

  // 7. Second customer far away: waitlist only
  const c2 = await login('9000000002', 'customer');
  me = await call('POST', '/me/address', { name: 'Far Customer', line1: 'House 1', line2: 'Station Road', city: 'Sihor', pincode: '364240', floor: 0 }, c2.token);
  ok(me.address.area === 'Station Road, Sihor 364240', 'address: ' + me.address.area);
  try { await call('POST', '/orders', { partnerId: list.partners.length ? list.partners[0].id : pd.partner.id, planId: plan.id, tier: 'standard', mode: 'instant', useCredit: false }, c2.token); err = null; } catch (e) { err = e; }
  ok(err && err.body.error === 'not_served', 'cannot order from a partner who does not serve your pincode');
  list = await call('GET', '/partners', null, c2.token); ok(!list.served, 'far customer: not served');
  await call('POST', '/waitlist', {}, c2.token);
  ps = await call('POST', '/partner/areas', { name: 'Sihor town', city: 'Sihor', pincode: '364240' }, ot); ok(ps.areas.length === 3, 'partner adds Sihor area');
  list = await call('GET', '/partners', null, c2.token); ok(list.served && list.partners[0].name === 'Mahesh Water Supply', 'Sihor customer now finds Mahesh (' + list.partners[0].area + ')');
  ok((await call('GET', '/notifications', null, c2.token)).some((n) => /now serves/.test(n.title)), 'Sihor waitlist notified');
  ps = await call('POST', `/partner/areas/${ps.areas[2].id}/remove`, {}, ot); ps = await call('POST', `/partner/areas/${ps.areas[1].id}/remove`, {}, ot); ok(ps.areas.length === 1, 'areas removed');
  try { await call('POST', `/partner/areas/${ps.areas[0].id}/remove`, {}, ot); err = null; } catch (e) { err = e; } ok(err, 'cannot remove last area');
  console.log('\nALL GOOD');
  db.end();
})().catch((e) => { console.error('FAIL', e.message); db.end(); process.exit(1); });
