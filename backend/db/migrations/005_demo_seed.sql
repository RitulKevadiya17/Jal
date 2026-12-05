-- =====================================================================
-- 005  DEMO DATA (Bhavnagar). Safe to run once on an empty database.
-- Login numbers (demo OTP 1234):
--   Customer with a plan : 9876500001  (Aarav Patel)
--   Partner owner        : 9876543210  (Ramesh Patel, fleet owner)
--   Riders               : 9876543211  (Suresh Patil), 9876543212 (Mohan A.)
--   Any other number     : new customer (or, as partner, joins Ramesh's team as a rider)
-- =====================================================================
DO $$
DECLARE
  plan11 UUID; plan18 UUID; plan27 UUID;
  today DATE := (now() AT TIME ZONE 'Asia/Kolkata')::date;
  u_ramesh UUID := '00000000-0000-0000-0001-000000000001';
  u_suresh UUID := '00000000-0000-0000-0001-000000000002';
  u_mohan  UUID := '00000000-0000-0000-0001-000000000003';
  u_shree  UUID := '00000000-0000-0000-0001-000000000004';
  u_kiran  UUID := '00000000-0000-0000-0001-000000000005';
  u_nilk   UUID := '00000000-0000-0000-0001-000000000006';
  p1 UUID := '00000000-0000-0000-0002-000000000001';
  p2 UUID := '00000000-0000-0000-0002-000000000002';
  p3 UUID := '00000000-0000-0000-0002-000000000003';
  p4 UUID := '00000000-0000-0000-0002-000000000004';
  r12 UUID := '00000000-0000-0000-0003-000000000012';
  r7  UUID := '00000000-0000-0000-0003-000000000007';
  r3  UUID := '00000000-0000-0000-0003-000000000003';
  m_ramesh UUID := '00000000-0000-0000-0004-000000000001';
  m_suresh UUID := '00000000-0000-0000-0004-000000000002';
  m_mohan  UUID := '00000000-0000-0000-0004-000000000003';
  slot_a UUID := '00000000-0000-0000-0005-000000000001';
  slot_b UUID := '00000000-0000-0000-0005-000000000002';
  slot_c UUID := '00000000-0000-0000-0005-000000000003';
  bank UUID   := '00000000-0000-0000-0006-000000000001';
  c RECORD; i INT := 0; uid UUID; aid UUID; oid UUID; sid UUID; v_price BIGINT; plan UUID;
BEGIN
  SELECT id INTO plan11 FROM plan_catalog WHERE jar_count = 11;
  SELECT id INTO plan18 FROM plan_catalog WHERE jar_count = 18;
  SELECT id INTO plan27 FROM plan_catalog WHERE jar_count = 27;

  -- ---------------- partners ----------------
  INSERT INTO users(id, phone, full_name) VALUES
    (u_ramesh, '+919876543210', 'Ramesh Patel'), (u_suresh, '+919876543211', 'Suresh Patil'),
    (u_mohan, '+919876543212', 'Mohan A.'), (u_shree, '+919876543220', 'Shree Aqua Services'),
    (u_kiran, '+919876543230', 'Kiran Mehta'), (u_nilk, '+919876543240', 'Nilkanth Jal');
  INSERT INTO user_roles(user_id, role) VALUES (u_ramesh,'partner_owner'),(u_suresh,'rider'),(u_mohan,'rider'),
    (u_shree,'partner_owner'),(u_kiran,'partner_owner'),(u_nilk,'partner_owner');

  INSERT INTO partners(id, owner_user_id, business_name, code, status, water_source, bis_licence_no, bis_valid_till, last_lab_test,
                       accepting_new, rating_avg, rating_count, created_at, approved_at) VALUES
    (p1, u_ramesh, 'Ramesh Patel', 'JLDP0123', 'active', 'Shree Aqua Plant, Sihor', 'CM/L-7012345', '2028-03-31', today - 33, true, 4.8, 312, '2024-02-01', '2024-02-03'),
    (p2, u_shree, 'Shree Aqua Services', 'JLDP0124', 'active', 'Own RO plant, Kalanala', 'CM/L-7012399', '2027-11-30', today - 20, true, 4.6, 198, '2023-06-01', '2023-06-02'),
    (p3, u_kiran, 'Kiran Mehta', 'JLDP0125', 'active', 'Ghogha Circle RO', 'CM/L-7013001', '2028-01-31', today - 12, true, 4.5, 87, now() - interval '40 days', now() - interval '38 days'),
    (p4, u_nilk, 'Nilkanth Jal', 'JLDP0126', 'active', 'Vidyanagar plant', 'CM/L-7011222', '2027-08-31', today - 45, false, 4.3, 140, '2025-01-10', '2025-01-12');

  INSERT INTO partner_service_areas(partner_id, name, kind, center_lat, center_lng, radius_m, pincodes, status, approved_at) VALUES
    (p1, 'Waghawadi Rd', 'circle', 21.7590, 72.1480, 3500, '{364002,364001}', 'approved', now()),
    (p2, 'Kalanala', 'circle', 21.7620, 72.1420, 3000, '{364001}', 'approved', now()),
    (p3, 'Ghogha Circle', 'circle', 21.7650, 72.1530, 3000, '{364001,364002}', 'approved', now()),
    (p4, 'Vidyanagar', 'circle', 21.7530, 72.1400, 3000, '{364002}', 'approved', now());

  -- rates (paise) — same structure for all, small differences
  INSERT INTO partner_rates(partner_id, plan_id, tier, price, approved_at)
  SELECT p.id, pl.id, t.tier, (CASE pl.jar_count WHEN 11 THEN 33000 WHEN 18 THEN 51100 ELSE 74900 END)
           * (CASE t.tier WHEN 'premium' THEN 1.16 ELSE 1 END)::numeric * p.k, now()
  FROM (VALUES (p1, 1.0), (p2, 1.02), (p3, 0.98), (p4, 1.0)) AS p(id, k)
  CROSS JOIN plan_catalog pl CROSS JOIN (VALUES ('standard'::floor_tier), ('premium'::floor_tier)) t(tier);
  UPDATE partner_rates SET price = round(price / 100.0) * 100;
  -- Ramesh's premium prices exactly as in the screens
  UPDATE partner_rates r SET price = v.price FROM (VALUES (11, 38500), (18, 59400), (27, 86900)) v(j, price), plan_catalog pl
   WHERE r.partner_id = p1 AND r.tier = 'premium' AND r.plan_id = pl.id AND pl.jar_count = v.j;

  INSERT INTO delivery_slots(id, partner_id, starts, ends) VALUES
    (slot_a, p1, '07:00', '09:00'), (slot_b, p1, '09:00', '11:00'), (slot_c, p1, '17:00', '19:00');
  INSERT INTO delivery_slots(partner_id, starts, ends) VALUES (p2,'06:00','10:00'), (p3,'08:00','13:00'), (p4,'07:00','09:00'), (p4,'17:00','19:00');

  INSERT INTO vehicles(id, partner_id, reg_number, model, kind) VALUES
    ('00000000-0000-0000-0007-000000000001', p1, 'GJ-04 HJ 2210', 'Tata Ace', 'four_wheeler'),
    ('00000000-0000-0000-0007-000000000002', p1, 'GJ-04 MN 8871', 'Two Wheeler', 'two_wheeler'),
    ('00000000-0000-0000-0007-000000000003', p1, 'GJ-04 QW 1140', 'Two Wheeler', 'two_wheeler');
  INSERT INTO routes(id, partner_id, name, vehicle_id) VALUES
    (r12, p1, 'Route 12', '00000000-0000-0000-0007-000000000001'),
    (r7,  p1, 'Route 7',  '00000000-0000-0000-0007-000000000002'),
    (r3,  p1, 'Route 3',  '00000000-0000-0000-0007-000000000003');
  INSERT INTO partner_members(id, partner_id, user_id, role, code, route_id, on_duty) VALUES
    (m_ramesh, p1, u_ramesh, 'owner', 'JLDP0123', r12, true),
    (m_suresh, p1, u_suresh, 'rider', 'JLDP0456', r7, true),
    (m_mohan,  p1, u_mohan,  'rider', 'JLDP0457', r3, true);
  INSERT INTO partner_members(partner_id, user_id, role, code) VALUES
    (p2, u_shree, 'owner', 'JLDP0124'), (p3, u_kiran, 'owner', 'JLDP0125'), (p4, u_nilk, 'owner', 'JLDP0126');

  INSERT INTO bank_accounts(id, partner_id, holder_name, bank_name, account_last4, account_token, ifsc, verified)
  VALUES (bank, p1, 'Ramesh Patel', 'HDFC Bank', '5678', 'tok_demo_hdfc', 'HDFC0001234', true);

  -- ---------------- customers of Ramesh (today's round) ----------------
  FOR c IN SELECT * FROM (VALUES
      ('+919876500001','Aarav Patel','Flat 4, Shree Complex','Waghawadi Road, Bhavnagar','364002',21.7600,72.1500,1,27,18,'standard',r12,slot_b,'Near Crystal Mall'),
      ('+919876500002','Neha Shah','B-12, Vidyanagar','Vidyanagar, Bhavnagar','364002',21.7585,72.1460,0,27,10,'standard',r12,slot_a,NULL),
      ('+919876500003','Kiran Joshi','A-9, Kalanala','Kalanala, Bhavnagar','364001',21.7610,72.1440,3,18,6,'premium',r12,slot_a,'Blue gate'),
      ('+919876500004','Pooja Desai','C-5, Waghawadi Road','Waghawadi Road, Bhavnagar','364002',21.7570,72.1490,2,27,20,'premium',r7,slot_b,NULL),
      ('+919876500005','Jignesh Rao','D-2, Sardarnagar','Sardarnagar, Bhavnagar','364002',21.7550,72.1510,0,11,4,'standard',r7,slot_b,NULL),
      ('+919876500006','Hetal Shah','12, Krishna Nagar','Krishnanagar, Bhavnagar','364001',21.7630,72.1470,1,18,9,'standard',r3,slot_a,NULL)
    ) AS t(phone, name, line1, area, pin, lat, lng, floor, jars, used, tier, route, slot, landmark)
  LOOP
    i := i + 1;
    uid := ('00000000-0000-0000-0010-' || lpad(i::text, 12, '0'))::uuid;
    aid := ('00000000-0000-0000-0011-' || lpad(i::text, 12, '0'))::uuid;
    oid := ('00000000-0000-0000-0012-' || lpad(i::text, 12, '0'))::uuid;
    sid := ('00000000-0000-0000-0013-' || lpad(i::text, 12, '0'))::uuid;
    plan := CASE c.jars WHEN 11 THEN plan11 WHEN 18 THEN plan18 ELSE plan27 END;
    SELECT r.price INTO v_price FROM partner_rates r WHERE r.partner_id = p1 AND r.plan_id = plan AND r.tier = c.tier::floor_tier;
    INSERT INTO users(id, phone, full_name, email) VALUES (uid, c.phone, c.name, CASE WHEN i = 1 THEN 'aaravpatel@email.com' END);
    INSERT INTO user_roles(user_id, role) VALUES (uid, 'customer');
    INSERT INTO addresses(id, user_id, line1, landmark, city, pincode, lat, lng, floor, is_default, line2)
      VALUES (aid, uid, c.line1, c.landmark, 'Bhavnagar', c.pin, c.lat, c.lng, c.floor, true, c.area);
    INSERT INTO orders(id, order_no, user_id, partner_id, address_id, type, plan_id, tier, jar_count, subtotal, save_mode, total, status, idempotency_key, created_at, paid_at)
      VALUES (oid, 'JL-' || (30100 + i), uid, p1, aid, 'plan', plan, c.tier::floor_tier, c.jars, v_price, 'none', v_price, 'paid', 'seed-' || i, now() - interval '21 days', now() - interval '21 days');
    INSERT INTO payments(order_id, provider_order_id, provider_payment_id, method, amount, status, signature_verified)
      VALUES (oid, 'order_demo_' || i, 'pay_demo_' || i, 'upi', v_price, 'captured', true);
    INSERT INTO subscriptions(id, user_id, partner_id, address_id, order_id, plan_id, tier, jars_total, jars_used, price_paid, starts_on, ends_on, status)
      VALUES (sid, uid, p1, aid, oid, plan, c.tier::floor_tier, c.jars, c.used, v_price, today - 21, today + 24, 'active');
    INSERT INTO schedules(subscription_id, frequency, jars_per_delivery, slot_id, route_id, effective_from)
      VALUES (sid, 'daily', CASE WHEN i IN (3,4) THEN 2 ELSE 1 END, c.slot, c.route, today - 21);
    INSERT INTO partner_connections(user_id, address_id, partner_id, order_id, status, requested_at, respond_by, responded_at, responded_by, route_id, rider_member_id, first_delivery_on)
      VALUES (uid, aid, p1, oid, 'accepted', now() - interval '21 days', now() - interval '21 days' + interval '2 hours', now() - interval '21 days' + interval '30 minutes', m_ramesh, c.route,
              (SELECT id FROM partner_members WHERE route_id = c.route), today - 20);
    INSERT INTO referral_accounts(user_id, code, give_limit, take_limit) VALUES (uid, 'JAL-' || upper(split_part(c.name, ' ', 1)) || i, 3, 10);
  END LOOP;

  -- Aarav = user ...0010-000000000001 ; referral history to match the screens
  uid := '00000000-0000-0000-0010-000000000001';
  -- people who gave Aarav levels (7) and people Aarav gave levels to (2)
  i := 0;
  FOR c IN SELECT * FROM (VALUES ('+919811100001','Amit Sharma',2500,'10 Jul'),('+919811100002','Pooja Patel',3000,'25 Jul'),
      ('+919811100003','Rajesh Mehta',3500,'02 Aug'),('+919811100004','Neha Desai',2500,'10 Aug'),('+919811100005','Kiran Joshi',3000,'18 Aug'),
      ('+919811100006','Hetal Shah',2500,'05 Sep'),('+919811100007','Vikram Rao',3500,'01 Oct')) AS t(phone, name, credit, d)
  LOOP
    i := i + 1;
    aid := ('00000000-0000-0000-0020-' || lpad(i::text, 12, '0'))::uuid;
    INSERT INTO users(id, phone, full_name) VALUES (aid, c.phone, c.name);
    INSERT INTO user_roles(user_id, role) VALUES (aid, 'customer');
    INSERT INTO referral_accounts(user_id, code, give_limit, take_limit) VALUES (aid, 'JAL-G' || i, 3, 10);
    INSERT INTO referral_invites(from_user_id, to_phone, to_user_id, slot_no, channel, status, expires_at, responded_at, created_at)
      VALUES (aid, '+919876500001', uid, 1, 'whatsapp', 'accepted', now() + interval '7 days', now() - (8 - i) * interval '10 days', now() - (8 - i) * interval '10 days');
  END LOOP;
  -- Aarav gave 2 levels (Rakesh, Sneha)
  INSERT INTO users(id, phone, full_name) VALUES ('00000000-0000-0000-0021-000000000001', '+919822200001', 'Rakesh Patel'),
                                                ('00000000-0000-0000-0021-000000000002', '+919822200002', 'Sneha Patel');
  INSERT INTO referral_invites(from_user_id, to_phone, to_user_id, slot_no, channel, status, expires_at, responded_at, created_at) VALUES
    (uid, '+919822200001', '00000000-0000-0000-0021-000000000001', 1, 'whatsapp', 'accepted', now(), '2026-08-12', '2026-08-12'),
    (uid, '+919822200002', '00000000-0000-0000-0021-000000000002', 2, 'whatsapp', 'accepted', now(), '2026-08-25', '2026-08-25');
  -- A pending request for Aarav (Hardik, Level 3)
  INSERT INTO users(id, phone, full_name) VALUES ('00000000-0000-0000-0022-000000000001', '+919833300001', 'Hardik Vaghasiya');
  INSERT INTO referral_accounts(user_id, code, give_limit, take_limit) VALUES ('00000000-0000-0000-0022-000000000001', 'JAL-HARDIK', 3, 10);
  INSERT INTO referral_invites(from_user_id, to_phone, slot_no, channel, status, expires_at)
    VALUES ('00000000-0000-0000-0022-000000000001', '+919876500001', 3, 'app', 'pending', now() + interval '7 days');
  -- Aarav's credit: received ₹380, used ₹255, available ₹125
  INSERT INTO credit_ledger(user_id, entry_type, state, amount, note, created_at) VALUES
    (uid, 'earned', 'available', 26300, 'Earlier referral credit', now() - interval '120 days'),
    (uid, 'earned', 'available', 3700, 'Rakesh Patel · Level 1', '2026-08-12'),
    (uid, 'earned', 'available', 4300, 'Sneha Patel · Level 2', '2026-08-25'),
    (uid, 'earned', 'available', 3700, 'Pooja Desai · Level 3', '2026-10-10'),
    (uid, 'used', 'available', -25500, 'Used on 27-bottle plan', now() - interval '21 days');

  -- ---------------- Ramesh's wallet history ----------------
  INSERT INTO partner_ledger(partner_id, entry_type, state, amount, note, created_at, available_at)
  SELECT p1, 'earning', 'available', v.amt, 'Daily earnings · ' || to_char(today - v.d, 'DD Mon'), (today - v.d)::timestamptz + interval '20 hours', (today - v.d)::timestamptz + interval '23 hours'
  FROM (VALUES (1,498000),(2,521000),(3,465000),(4,532000),(5,490000),(6,511000)) v(d, amt);
  INSERT INTO partner_ledger(partner_id, entry_type, state, amount, note, created_at, available_at) VALUES
    (p1, 'earning', 'available', 410000, 'Today · credited deliveries', now() - interval '3 hours', now() - interval '1 hour'),
    (p1, 'earning', 'processing', 132000, 'Today · in issue window', now() - interval '1 hour', now() + interval '2 hours'),
    (p1, 'bonus', 'available', 100000, 'Joining bonus · Amit Patel', '2026-10-28', '2026-10-28'),
    (p1, 'bonus', 'available', 100000, 'Joining bonus · Rakesh Kumar', '2026-10-25', '2026-10-25');
  INSERT INTO payouts(partner_id, bank_account_id, amount, status, idempotency_key, requested_at, completed_at) VALUES
    (p1, bank, 200000, 'transferred', 'seed-po-1', now() - interval '7 days', now() - interval '7 days'),
    (p1, bank, 300000, 'transferred', 'seed-po-2', now() - interval '10 days', now() - interval '10 days'),
    (p1, bank, 100000, 'failed', 'seed-po-3', now() - interval '15 days', NULL);
  -- withdrawals reduce the available balance so it matches ₹4,850 + today's ₹4,100
  INSERT INTO partner_ledger(partner_id, entry_type, state, amount, note, created_at)
  SELECT p1, 'withdrawal', 'available', -(SELECT COALESCE(SUM(amount), 0) FROM partner_ledger WHERE partner_id = p1 AND state = 'available') + 485000,
         'Earlier withdrawals (net)', now() - interval '6 days';

  -- Partner referrals (Ramesh referred 5 partners)
  i := 0;
  FOR c IN SELECT * FROM (VALUES ('Amit Patel', '2026-10-10', 15, 'bonus_paid'), ('Rakesh Kumar', '2026-10-05', 15, 'bonus_paid'),
      ('Suresh Yadav', '2026-11-18', 9, 'in_progress'), ('Manish Singh', '2026-11-20', 7, 'in_progress'), ('Karan Shah', '2026-09-12', 8, 'not_eligible')) AS t(name, joined, days, st)
  LOOP
    i := i + 1;
    aid := ('00000000-0000-0000-0030-' || lpad(i::text, 12, '0'))::uuid;
    oid := ('00000000-0000-0000-0031-' || lpad(i::text, 12, '0'))::uuid;
    INSERT INTO users(id, phone, full_name) VALUES (aid, '+91985550000' || i, c.name);
    INSERT INTO partners(id, owner_user_id, business_name, code, status, created_at) VALUES (oid, aid, c.name, 'JLDP09' || lpad(i::text, 2, '0'), CASE WHEN c.st = 'not_eligible' THEN 'suspended' ELSE 'active' END::partner_status, c.joined::date);
    INSERT INTO partner_referrals(referrer_partner_id, referee_partner_id, eligible_days, required_days, deadline, status, created_at)
      VALUES (p1, oid, c.days, 15, c.joined::date + 60, c.st, c.joined::date);
  END LOOP;

  -- ---------------- business directory ----------------
  i := 0;
  FOR c IN SELECT * FROM (VALUES
      ('Patel Electricals', 1, 'All types of electrical work, wiring, lighting, fan, inverter, etc.', 21.7605, 72.1490),
      ('Shree Electric Service', 1, 'House wiring and appliance repair.', 21.7650, 72.1520),
      ('Apex Electrical Works', 1, 'Commercial and home electrical contracts.', 21.7700, 72.1600),
      ('Jalaram Electrical', 1, 'Motor rewinding, inverter and fan repair.', 21.7480, 72.1350),
      ('Nirmal Electrician', 1, 'Quick home visits for electrical faults.', 21.7450, 72.1700),
      ('Patel Kirana Store', 2, 'All daily grocery items, home needs and household products available.', 21.7600, 72.1500),
      ('Shree Embroidery Works', 3, 'Custom embroidery for sarees and dress materials.', 21.7560, 72.1410)) AS t(name, cat, descr, lat, lng)
  LOOP
    i := i + 1;
    uid := CASE WHEN i = 6 THEN '00000000-0000-0000-0010-000000000001'::uuid ELSE ('00000000-0000-0000-0040-' || lpad(i::text, 12, '0'))::uuid END;
    IF i <> 6 THEN INSERT INTO users(id, phone, full_name) VALUES (uid, '+91986660000' || i, c.name); END IF;
    aid := ('00000000-0000-0000-0041-' || lpad(i::text, 12, '0'))::uuid;
    INSERT INTO addresses(id, user_id, label, line1, line2, city, pincode, lat, lng, is_default)
      VALUES (aid, uid, 'Business', 'Shop No. ' || (10 + i) || ', Shree Complex', 'Waghawadi Road', 'Bhavnagar', '364002', c.lat, c.lng, i <> 6);
    INSERT INTO business_profiles(user_id, name, category_id, address_id, contact_phone, whatsapp_phone, description, hours, is_listed, status)
      VALUES (uid, c.name, c.cat, aid, '+919876543210', '+919876543210', c.descr,
              '[{"days":"Mon - Sat","open":"9:00 AM","close":"8:00 PM"},{"days":"Sunday","open":"9:00 AM","close":"2:00 PM"}]', true, 'live');
  END LOOP;

  -- a couple of notifications for Aarav
  INSERT INTO notifications(user_id, category, title, body) VALUES
    ('00000000-0000-0000-0010-000000000001', 'referral', 'New level request', 'Hardik Vaghasiya wants to give you Level 3.'),
    ('00000000-0000-0000-0010-000000000001', 'delivery', 'Delivered', 'Your bottle was delivered by Ramesh Patel.');
END $$;
