-- =====================================================================
-- 009  Plans v2 (see "JalLink plans, discounts and referrals" doc)
--   * Suppliers deliver in map zones (circle: centre pin + radius) with a
--     price per 20 L jar for each zone: normal, and premium for upper floors
--     without a lift. Customers are matched by their address pin.
--   * Plan kinds: daily, alternate days, jar pack, monthly bill.
--   * Checkout: plan price - supplier offer + JalLink fee - one JalLink
--     discount (coupon / referral welcome / credit) + jar deposit.
--   * JalLink commission % comes out of the supplier's per-jar earning.
--   * Simple referral: friend gets a welcome discount, referrer gets credit
--     after the friend's first delivery. Credit is discount-only.
--   * Variable AutoPay (simulated until a payment gateway is connected).
--   * Leave-at-door deliveries with a photo; account deletion.
-- Every number is a setting so the admin web app can change it later.
-- =====================================================================

INSERT INTO settings(key, value, description) VALUES
 ('platform_fee_paise',            '1000',      'JalLink fee per plan or monthly bill, paid by the customer (paise)'),
 ('commission_pct',                '3',         'JalLink commission % taken from the supplier''s plan price'),
 ('referral_reward_paise',         '10000',     'Credit the referrer gets after the friend''s first delivery (paise)'),
 ('referral_friend_discount_paise','5000',      'Discount the referred friend gets on their first plan (paise)'),
 ('referral_monthly_limit',        '10',        'Most referral rewards one customer can earn in a month'),
 ('credit_expiry_days',            '180',       'Days before earned credit expires'),
 ('max_jallink_discount_pct',      '50',        'Largest JalLink discount on one plan, % of the plan price'),
 ('plan_validity_days',            '60',        'Days a prepaid jar plan stays valid (pauses extend it)'),
 ('bill_grace_days',               '3',         'Days deliveries continue after a monthly bill fails'),
 ('renew_at_jars_left',            '3',         'AutoPay renews a plan when this many jars are left'),
 ('autopay_notice_hours',          '24',        'Hours between the AutoPay notice and the charge'),
 ('autopay_default_max_paise',     '200000',    'AutoPay limit suggested to customers (paise)'),
 ('pack_sizes',                    '[10,20,50]','Jar pack sizes customers can buy'),
 ('lift_means_normal_price',       'true',      'Homes with a lift pay the normal price on any floor'),
 ('zone_radius_min_m',             '300',       'Smallest delivery zone radius (metres)'),
 ('zone_radius_max_m',             '15000',     'Largest delivery zone radius (metres)')
ON CONFLICT (key) DO NOTHING;

-- ---------------------------------------------------------------- zones
ALTER TABLE partner_service_areas ADD COLUMN IF NOT EXISTS price_normal  BIGINT CHECK (price_normal  IS NULL OR price_normal  > 0);
ALTER TABLE partner_service_areas ADD COLUMN IF NOT EXISTS price_premium BIGINT CHECK (price_premium IS NULL OR price_premium > 0);
UPDATE partner_service_areas SET price_normal = 2000 WHERE price_normal IS NULL;
UPDATE partner_service_areas SET price_premium = 2300 WHERE price_premium IS NULL;
ALTER TABLE partner_service_areas ALTER COLUMN price_normal SET NOT NULL;
ALTER TABLE partner_service_areas ALTER COLUMN price_premium SET NOT NULL;

-- ---------------------------------------------------------------- addresses
ALTER TABLE addresses ADD COLUMN IF NOT EXISTS has_lift      BOOLEAN NOT NULL DEFAULT false;
ALTER TABLE addresses ADD COLUMN IF NOT EXISTS leave_at_door BOOLEAN NOT NULL DEFAULT false;
ALTER TABLE addresses ADD COLUMN IF NOT EXISTS society       TEXT;
ALTER TABLE addresses ADD COLUMN IF NOT EXISTS accuracy_m    REAL;

-- ---------------------------------------------------------------- suppliers
ALTER TABLE partners ADD COLUMN IF NOT EXISTS jar_deposit BIGINT NOT NULL DEFAULT 0 CHECK (jar_deposit >= 0);

CREATE TABLE IF NOT EXISTS partner_offers (
  id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  partner_id      UUID NOT NULL REFERENCES partners(id) ON DELETE CASCADE,
  title           TEXT NOT NULL,
  kind            TEXT NOT NULL CHECK (kind IN ('percent','flat_per_jar')),
  value           INTEGER NOT NULL CHECK (value > 0),          -- percent, or paise per jar
  min_jars        INTEGER NOT NULL DEFAULT 0 CHECK (min_jars >= 0),
  first_plan_only BOOLEAN NOT NULL DEFAULT false,
  is_active       BOOLEAN NOT NULL DEFAULT true,
  created_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
  CHECK (kind <> 'percent' OR value <= 50)
);
CREATE INDEX IF NOT EXISTS idx_partner_offers_live ON partner_offers(partner_id) WHERE is_active;

-- ---------------------------------------------------------------- orders
ALTER TABLE orders ADD COLUMN IF NOT EXISTS plan_kind        TEXT;
ALTER TABLE orders ADD COLUMN IF NOT EXISTS area_id          UUID REFERENCES partner_service_areas(id);
ALTER TABLE orders ADD COLUMN IF NOT EXISTS price_per_jar    BIGINT;
ALTER TABLE orders ADD COLUMN IF NOT EXISTS supplier_offer   BIGINT NOT NULL DEFAULT 0 CHECK (supplier_offer >= 0);
ALTER TABLE orders ADD COLUMN IF NOT EXISTS supplier_offer_id UUID REFERENCES partner_offers(id);
ALTER TABLE orders ADD COLUMN IF NOT EXISTS platform_fee     BIGINT NOT NULL DEFAULT 0 CHECK (platform_fee >= 0);
ALTER TABLE orders ADD COLUMN IF NOT EXISTS deposit          BIGINT NOT NULL DEFAULT 0 CHECK (deposit >= 0);
ALTER TABLE orders ADD COLUMN IF NOT EXISTS jallink_discount_kind TEXT CHECK (jallink_discount_kind IN ('coupon','welcome','credit'));
ALTER TABLE orders ADD COLUMN IF NOT EXISTS commission_pct   NUMERIC(5,2) NOT NULL DEFAULT 0;
ALTER TABLE orders ADD COLUMN IF NOT EXISTS via_autopay      BOOLEAN NOT NULL DEFAULT false;
-- the bill now has more lines: replace the old total check (old rows are not re-checked)
DO $$ DECLARE c TEXT; BEGIN
  FOR c IN SELECT conname FROM pg_constraint WHERE conrelid = 'orders'::regclass AND contype = 'c'
           AND pg_get_constraintdef(oid) LIKE '%total = %' LOOP
    EXECUTE format('ALTER TABLE orders DROP CONSTRAINT %I', c);
  END LOOP;
END $$;
ALTER TABLE orders ADD CONSTRAINT orders_total_v2
  CHECK (total = subtotal - supplier_offer - promo_discount - credit_used + platform_fee + deposit) NOT VALID;

-- ---------------------------------------------------------------- plans
ALTER TYPE sub_status ADD VALUE IF NOT EXISTS 'queued';          -- paid renewal waiting for the current plan to finish
ALTER TABLE subscriptions ALTER COLUMN plan_id DROP NOT NULL;
ALTER TABLE subscriptions ADD COLUMN IF NOT EXISTS plan_kind TEXT NOT NULL DEFAULT 'daily'
  CHECK (plan_kind IN ('daily','alternate','pack','monthly_bill'));
ALTER TABLE subscriptions ADD COLUMN IF NOT EXISTS jars_per_delivery SMALLINT NOT NULL DEFAULT 1 CHECK (jars_per_delivery BETWEEN 1 AND 5);
ALTER TABLE subscriptions ADD COLUMN IF NOT EXISTS area_id UUID REFERENCES partner_service_areas(id);
ALTER TABLE subscriptions ADD COLUMN IF NOT EXISTS price_per_jar BIGINT;                 -- locked for this plan
ALTER TABLE subscriptions ADD COLUMN IF NOT EXISTS cash_for_jars BIGINT NOT NULL DEFAULT 0; -- what the customer paid for the jars (no fee, no deposit)
ALTER TABLE subscriptions ADD COLUMN IF NOT EXISTS credit_for_jars BIGINT NOT NULL DEFAULT 0;
ALTER TABLE subscriptions ADD COLUMN IF NOT EXISTS supplier_net_per_jar NUMERIC(12,2);    -- supplier earning per delivered jar (paise)
ALTER TABLE subscriptions ADD COLUMN IF NOT EXISTS auto_renew BOOLEAN NOT NULL DEFAULT false;
ALTER TABLE subscriptions ADD COLUMN IF NOT EXISTS payment_due_since DATE;               -- monthly bill not paid
ALTER TABLE subscriptions ADD COLUMN IF NOT EXISTS refunded_cash BIGINT NOT NULL DEFAULT 0;
ALTER TABLE subscriptions ADD COLUMN IF NOT EXISTS refunded_credit BIGINT NOT NULL DEFAULT 0;

-- ---------------------------------------------------------------- jars at home + deposit
CREATE TABLE IF NOT EXISTS jar_holdings (
  user_id       UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  partner_id    UUID NOT NULL REFERENCES partners(id) ON DELETE CASCADE,
  jars          INTEGER NOT NULL DEFAULT 0 CHECK (jars >= 0),
  deposit_rate  BIGINT NOT NULL DEFAULT 0,
  deposit_paid  BIGINT NOT NULL DEFAULT 0 CHECK (deposit_paid >= 0),
  return_requested_at TIMESTAMPTZ,
  updated_at    TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (user_id, partner_id)
);

-- ---------------------------------------------------------------- referral v2
CREATE TABLE IF NOT EXISTS referrals (
  id               UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  referrer_user_id UUID NOT NULL REFERENCES users(id),
  friend_user_id   UUID NOT NULL UNIQUE REFERENCES users(id),
  status           TEXT NOT NULL DEFAULT 'joined' CHECK (status IN ('joined','rewarded','blocked')),
  block_reason     TEXT,
  friend_order_id  UUID REFERENCES orders(id),
  rewarded_at      TIMESTAMPTZ,
  created_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
  CHECK (referrer_user_id <> friend_user_id)
);
CREATE INDEX IF NOT EXISTS idx_referrals_referrer ON referrals(referrer_user_id);

-- ---------------------------------------------------------------- AutoPay (variable mandate)
CREATE TABLE IF NOT EXISTS autopay_mandates (
  id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id     UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  partner_id  UUID NOT NULL REFERENCES partners(id),
  max_amount  BIGINT NOT NULL CHECK (max_amount > 0),
  method      TEXT NOT NULL DEFAULT 'upi',
  status      TEXT NOT NULL DEFAULT 'active' CHECK (status IN ('active','revoked')),
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  revoked_at  TIMESTAMPTZ
);
CREATE UNIQUE INDEX IF NOT EXISTS uq_active_mandate ON autopay_mandates(user_id, partner_id) WHERE status = 'active';

CREATE TABLE IF NOT EXISTS monthly_bills (
  id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  subscription_id UUID NOT NULL REFERENCES subscriptions(id),
  user_id         UUID NOT NULL REFERENCES users(id),
  partner_id      UUID NOT NULL REFERENCES partners(id),
  month           DATE NOT NULL,                       -- first day of the month billed
  jars            INTEGER NOT NULL,
  amount          BIGINT NOT NULL,                     -- jars x price + fee - discount
  breakdown       JSONB NOT NULL,
  status          TEXT NOT NULL DEFAULT 'open' CHECK (status IN ('open','paid','failed')),
  order_id        UUID REFERENCES orders(id),
  created_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (subscription_id, month)
);

CREATE TABLE IF NOT EXISTS autopay_charges (
  id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  mandate_id      UUID REFERENCES autopay_mandates(id),
  user_id         UUID NOT NULL REFERENCES users(id),
  partner_id      UUID NOT NULL REFERENCES partners(id),
  subscription_id UUID REFERENCES subscriptions(id),   -- the plan being renewed / billed
  bill_id         UUID REFERENCES monthly_bills(id),
  kind            TEXT NOT NULL CHECK (kind IN ('renewal','bill')),
  amount          BIGINT NOT NULL CHECK (amount > 0),
  breakdown       JSONB NOT NULL,                      -- frozen when the notice is sent
  notify_at       TIMESTAMPTZ NOT NULL,
  charge_at       TIMESTAMPTZ NOT NULL,
  status          TEXT NOT NULL DEFAULT 'scheduled' CHECK (status IN ('scheduled','charged','failed','cancelled','needs_approval')),
  order_id        UUID REFERENCES orders(id),
  failure_reason  TEXT,
  created_at      TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX IF NOT EXISTS uq_open_renewal ON autopay_charges(subscription_id) WHERE kind = 'renewal' AND status IN ('scheduled','needs_approval');

-- ---------------------------------------------------------------- leave at door
CREATE TABLE IF NOT EXISTS delivery_photos (
  delivery_id UUID PRIMARY KEY REFERENCES deliveries(id) ON DELETE CASCADE,
  mime        TEXT NOT NULL CHECK (mime IN ('image/jpeg','image/png','image/webp')),
  data        BYTEA NOT NULL,
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);
ALTER TABLE deliveries ADD COLUMN IF NOT EXISTS left_at_door BOOLEAN NOT NULL DEFAULT false;

-- ---------------------------------------------------------------- JalLink coupons
INSERT INTO discount_rules(code, title, kind, value, min_order, first_order_only, per_user_limit)
VALUES ('WELCOME50', '₹50 off your first plan', 'flat', 5000, 20000, true, 1)
ON CONFLICT (code) DO NOTHING;

-- ---------------------------------------------------------------- deliveries: plans that wait for a bill stop after the grace days
CREATE OR REPLACE FUNCTION generate_deliveries(p_partner UUID, p_date DATE) RETURNS INTEGER LANGUAGE plpgsql AS $$
DECLARE n INTEGER; grace INTEGER := COALESCE((SELECT (value)::int FROM settings WHERE key = 'bill_grace_days'), 3);
BEGIN
  INSERT INTO deliveries (subscription_id, user_id, partner_id, member_id, route_id, address_id,
                          delivery_date, slot_id, tier, jars, status, handover_code_hash, qr_nonce)
  SELECT s.id, s.user_id, s.partner_id,
         (SELECT m.id FROM partner_members m WHERE m.route_id = sc.route_id AND m.is_active LIMIT 1),
         sc.route_id, s.address_id, p_date, sc.slot_id, s.tier,
         LEAST(sc.jars_per_delivery, s.jars_total - s.jars_used),
         'scheduled', '', encode(gen_random_bytes(12), 'hex')
  FROM subscriptions s
  JOIN LATERAL (SELECT * FROM schedules x WHERE x.subscription_id = s.id
                AND x.effective_from <= p_date AND (x.effective_to IS NULL OR x.effective_to >= p_date)
                ORDER BY x.effective_from DESC, x.created_at DESC LIMIT 1) sc ON true
  WHERE s.partner_id = p_partner
    AND s.status = 'active'
    AND s.plan_kind <> 'pack'
    AND p_date BETWEEN s.starts_on AND s.ends_on
    AND s.jars_used < s.jars_total
    AND (s.payment_due_since IS NULL OR p_date <= s.payment_due_since + grace)
    AND schedule_due(sc, p_date)
    AND NOT EXISTS (SELECT 1 FROM subscription_pauses ps WHERE ps.subscription_id = s.id AND ps.cancelled_at IS NULL
                    AND p_date BETWEEN ps.from_date AND ps.to_date)
  ON CONFLICT (subscription_id, delivery_date) WHERE subscription_id IS NOT NULL DO NOTHING;
  GET DIAGNOSTICS n = ROW_COUNT;
  RETURN n;
END $$;

-- ---------------------------------------------------------------- deleted accounts free their phone number
ALTER TABLE users DROP CONSTRAINT IF EXISTS users_phone_check;
ALTER TABLE users ADD CONSTRAINT users_phone_check CHECK (phone ~ '^\+91[6-9][0-9]{9}$' OR (status = 'deleted' AND phone LIKE 'deleted:%'));

-- AutoPay / refund notices use their own category
ALTER TABLE notifications DROP CONSTRAINT IF EXISTS notifications_category_check;
ALTER TABLE notifications ADD CONSTRAINT notifications_category_check
  CHECK (category IN ('delivery','plan','referral','offer','partner','system','payment'));
