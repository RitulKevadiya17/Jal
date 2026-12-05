-- Runs the brief's worked example through the real tables and checks the numbers.
-- C1 buys ₹1,000 with the instant discount. C2, C3, C4 support C1 with ₹1,000, ₹2,000, ₹1,000 plans.
-- Expected: C1 credit ₹200, C1 GIVE 0 of 3, each of C2–C4 TAKE 9 of 10; C1's next ₹1,000 plan costs ₹800.
BEGIN;

INSERT INTO users(id, phone, full_name) VALUES
 ('00000000-0000-0000-0000-0000000000c1','+919800000001','C1'),
 ('00000000-0000-0000-0000-0000000000c2','+919800000002','C2'),
 ('00000000-0000-0000-0000-0000000000c3','+919800000003','C3'),
 ('00000000-0000-0000-0000-0000000000c4','+919800000004','C4'),
 ('00000000-0000-0000-0000-0000000000a0','+919800000010','Ramesh Patel');

INSERT INTO referral_accounts(user_id, code, give_limit, take_limit)
SELECT id, 'JAL-'||full_name, (SELECT value::int FROM settings WHERE key='referral_give_slots'),
       (SELECT value::int FROM settings WHERE key='referral_take_slots')
FROM users WHERE full_name LIKE 'C_';

INSERT INTO partners(id, owner_user_id, business_name, code, status)
VALUES ('00000000-0000-0000-0000-0000000000b0','00000000-0000-0000-0000-0000000000a0','Ramesh Patel','JLP0123','active');

INSERT INTO addresses(id,user_id,line1,city,pincode,lat,lng,floor,is_default)
SELECT gen_random_uuid(), id, 'Flat 4', 'Bhavnagar', '364002', 21.76, 72.15, 1, true FROM users WHERE full_name LIKE 'C_';

-- helper to place a paid order
CREATE TEMP TABLE t_orders(buyer TEXT, price BIGINT, mode save_mode, referrer TEXT, n INT);
INSERT INTO t_orders VALUES ('C1',100000,'instant',NULL,1),('C2',100000,'referral','C1',2),('C3',200000,'referral','C1',3),('C4',100000,'referral','C1',4);

INSERT INTO orders(order_no,user_id,partner_id,address_id,type,tier,jar_count,subtotal,save_mode,instant_discount_pct,instant_discount,referrer_user_id,total,status,idempotency_key,paid_at)
SELECT 'JL-T'||t.n, b.id, '00000000-0000-0000-0000-0000000000b0', a.id, 'plan','standard',27, t.price, t.mode,
       CASE WHEN t.mode='instant' THEN 5 ELSE 0 END,
       CASE WHEN t.mode='instant' THEN t.price*5/100 ELSE 0 END,
       r.id,
       t.price - CASE WHEN t.mode='instant' THEN t.price*5/100 ELSE 0 END,
       'paid','k'||t.n, now()
FROM t_orders t JOIN users b ON b.full_name=t.buyer JOIN addresses a ON a.user_id=b.id LEFT JOIN users r ON r.full_name=t.referrer;

-- referral uses + credit (what the backend does at payment capture)
INSERT INTO referral_uses(order_id, referrer_user_id, buyer_user_id, referral_pct, base_amount, credit_amount)
SELECT o.id, o.referrer_user_id, o.user_id, 5, o.subtotal, o.subtotal*5/100
FROM orders o WHERE o.save_mode='referral';

INSERT INTO credit_ledger(user_id, entry_type, state, amount, referral_use_id, available_at)
SELECT referrer_user_id, 'earned', 'available', credit_amount, id, now() FROM referral_uses;

-- C1's next purchase uses all credit
INSERT INTO orders(order_no,user_id,partner_id,address_id,type,tier,jar_count,subtotal,save_mode,credit_used,total,status,idempotency_key)
SELECT 'JL-T5', u.id, '00000000-0000-0000-0000-0000000000b0', a.id, 'recharge','standard',27, 100000, 'none',
       (SELECT available FROM v_credit_balance WHERE user_id=u.id),
       100000 - (SELECT available FROM v_credit_balance WHERE user_id=u.id), 'created','k5'
FROM users u JOIN addresses a ON a.user_id=u.id WHERE u.full_name='C1';

-- ---- checks ----
DO $$
DECLARE c1 uuid := '00000000-0000-0000-0000-0000000000c1'; v record;
BEGIN
  SELECT * INTO v FROM v_credit_balance WHERE user_id=c1;
  ASSERT v.available = 20000, 'C1 credit should be ₹200, got '||v.available;
  SELECT * INTO v FROM v_referral_slots WHERE user_id=c1;
  ASSERT v.give_limit - v.give_used = 0, 'C1 GIVE left should be 0';
  ASSERT v.take_limit - v.take_used = 10, 'C1 TAKE left should be 10';
  FOR v IN SELECT * FROM v_referral_slots WHERE code IN ('JAL-C2','JAL-C3','JAL-C4') LOOP
    ASSERT v.take_limit - v.take_used = 9, v.code||' TAKE left should be 9';
    ASSERT v.give_limit - v.give_used = 3, v.code||' GIVE left should be 3';
  END LOOP;
  ASSERT (SELECT total FROM orders WHERE order_no='JL-T5') = 80000, 'C1 next plan should cost ₹800';
  RAISE NOTICE 'Worked example OK: C1 credit ₹200, GIVE 0/3, C2–C4 TAKE 9/10, next plan ₹800';
END $$;

-- constraint checks: these must FAIL
DO $$ BEGIN
  BEGIN
    INSERT INTO orders(order_no,user_id,partner_id,address_id,type,tier,jar_count,subtotal,save_mode,instant_discount,referrer_user_id,total,idempotency_key)
    SELECT 'BAD1',u.id,'00000000-0000-0000-0000-0000000000b0',a.id,'plan','standard',27,100000,'referral',5000,'00000000-0000-0000-0000-0000000000c1',95000,'bad1'
    FROM users u JOIN addresses a ON a.user_id=u.id WHERE u.full_name='C2';
    RAISE EXCEPTION 'referral + instant discount was accepted';
  EXCEPTION WHEN check_violation THEN RAISE NOTICE 'OK: cannot take instant discount and support a referrer on one order';
  END;
  BEGIN
    INSERT INTO orders(order_no,user_id,partner_id,address_id,type,tier,jar_count,subtotal,total,idempotency_key)
    SELECT 'BAD2',u.id,'00000000-0000-0000-0000-0000000000b0',a.id,'plan','standard',27,100000,90000,'bad2'
    FROM users u JOIN addresses a ON a.user_id=u.id WHERE u.full_name='C2';
    RAISE EXCEPTION 'unbalanced bill accepted';
  EXCEPTION WHEN check_violation THEN RAISE NOTICE 'OK: bill must add up';
  END;
  BEGIN
    UPDATE settings SET value='6', updated_by=NULL WHERE key='instant_discount_pct';
    ASSERT (SELECT count(*) FROM settings_history WHERE key='instant_discount_pct') = 2, 'history not recorded';
    RAISE NOTICE 'OK: admin setting change recorded in settings_history';
  END;
  ASSERT tier_for_floor(1::smallint)='standard' AND tier_for_floor(2::smallint)='premium', 'floor tier rule';
  RAISE NOTICE 'OK: floor 1 = standard, floor 2 = premium';
END $$;

ROLLBACK;
