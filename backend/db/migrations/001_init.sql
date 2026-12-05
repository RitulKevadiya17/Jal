-- =====================================================================
-- JalLink database schema  ·  PostgreSQL 16
-- One database serves: customer app, delivery partner app, admin web.
--
-- Design rules
--   * Every business rule number (discount %, referral %, slots, cut-off,
--     issue window, partner pay, tiers, rewards) lives in a table the admin
--     web can edit. No rule is hard-coded in the apps.
--   * Money is stored in paise (BIGINT). ₹749.00 = 74900.
--   * Money movements are append-only ledgers (credit_ledger, partner_ledger).
--     Balances are derived; corrections are new rows, never edits.
--   * Every table has created_at; mutable tables have updated_at.
--   * audit_log records every admin / system write with before/after.
-- =====================================================================

CREATE EXTENSION IF NOT EXISTS pgcrypto;   -- gen_random_uuid()
CREATE EXTENSION IF NOT EXISTS citext;     -- case-insensitive codes / emails

-- ---------------------------------------------------------------------
-- Enums
-- ---------------------------------------------------------------------
CREATE TYPE user_status        AS ENUM ('active','blocked','deleted');
CREATE TYPE app_role           AS ENUM ('customer','partner_owner','rider');
CREATE TYPE gender_t           AS ENUM ('male','female','other','unspecified');
CREATE TYPE floor_tier         AS ENUM ('standard','premium');      -- ground/1st vs 2nd+
CREATE TYPE partner_status     AS ENUM ('pending','active','suspended','rejected');
CREATE TYPE member_role        AS ENUM ('owner','rider');
CREATE TYPE doc_status         AS ENUM ('pending','verified','rejected','expired');
CREATE TYPE sub_status         AS ENUM ('pending_payment','active','paused','completed','cancelled','expired');
CREATE TYPE frequency_t        AS ENUM ('daily','alternate','weekdays');
CREATE TYPE delivery_status    AS ENUM ('scheduled','skipped','out_for_delivery','delivered','completed','issue','failed','cancelled');
CREATE TYPE proof_method       AS ENUM ('qr','code','photo');
CREATE TYPE order_type         AS ENUM ('plan','recharge','bulk','plan_change');
CREATE TYPE order_status       AS ENUM ('created','paid','failed','refunded','partially_refunded','cancelled');
CREATE TYPE save_mode          AS ENUM ('instant','referral','none');
CREATE TYPE payment_status     AS ENUM ('created','authorized','captured','failed','refunded');
CREATE TYPE invite_status      AS ENUM ('pending','accepted','declined','expired','cancelled');
CREATE TYPE credit_entry_t     AS ENUM ('earned','used','reversed','adjustment','expired');
CREATE TYPE credit_state       AS ENUM ('pending','available','void');
CREATE TYPE ledger_entry_t     AS ENUM ('earning','bonus','tier_reward','deduction','withdrawal','withdrawal_reversal','adjustment');
CREATE TYPE ledger_state       AS ENUM ('processing','available','held','void');
CREATE TYPE payout_status      AS ENUM ('requested','processing','transferred','failed','cancelled');
CREATE TYPE ticket_status      AS ENUM ('open','partner_responded','escalated','resolved','closed');
CREATE TYPE ticket_resolution  AS ENUM ('replace_next','replace_today','refund_jar','credit_jar','rejected');
CREATE TYPE listing_status     AS ENUM ('draft','live','hidden','removed');
CREATE TYPE discount_kind      AS ENUM ('percent','flat');
CREATE TYPE actor_t            AS ENUM ('customer','partner','rider','admin','system');

-- ---------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION touch_updated_at() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN NEW.updated_at := now(); RETURN NEW; END $$;

-- =====================================================================
-- 1. ADMIN-CONTROLLED SETTINGS  (the admin web edits these)
-- =====================================================================

-- Single source for every tunable rule. value is JSON so one table holds
-- numbers, times and lists. Every change is copied to settings_history.
CREATE TABLE settings (
  key           TEXT PRIMARY KEY,
  value         JSONB NOT NULL,
  description   TEXT NOT NULL,
  updated_by    UUID,                      -- admin_users.id
  updated_at    TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE settings_history (
  id            BIGSERIAL PRIMARY KEY,
  key           TEXT NOT NULL REFERENCES settings(key),
  old_value     JSONB,
  new_value     JSONB NOT NULL,
  changed_by    UUID,
  reason        TEXT,
  changed_at    TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE OR REPLACE FUNCTION settings_track() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  INSERT INTO settings_history(key, old_value, new_value, changed_by)
  VALUES (NEW.key, CASE WHEN TG_OP='UPDATE' THEN OLD.value END, NEW.value, NEW.updated_by);
  RETURN NULL;
END $$;
CREATE TRIGGER trg_settings_touch BEFORE UPDATE ON settings
  FOR EACH ROW EXECUTE FUNCTION touch_updated_at();
CREATE TRIGGER trg_settings_track AFTER INSERT OR UPDATE ON settings
  FOR EACH ROW EXECUTE FUNCTION settings_track();

-- Promo codes / campaign discounts on top of the base rules.
CREATE TABLE discount_rules (
  id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  code            CITEXT UNIQUE,                  -- NULL = automatic campaign
  title           TEXT NOT NULL,
  kind            discount_kind NOT NULL,
  value           INTEGER NOT NULL CHECK (value > 0),   -- percent or paise
  max_discount    BIGINT,                         -- cap in paise (percent kind)
  min_order       BIGINT NOT NULL DEFAULT 0,
  applies_to      order_type[] NOT NULL DEFAULT '{plan,recharge}',
  first_order_only BOOLEAN NOT NULL DEFAULT false,
  stackable_with_instant BOOLEAN NOT NULL DEFAULT false,
  usage_limit     INTEGER,                        -- total uses
  per_user_limit  INTEGER NOT NULL DEFAULT 1,
  starts_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
  ends_at         TIMESTAMPTZ,
  is_active       BOOLEAN NOT NULL DEFAULT true,
  created_by      UUID,
  created_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
  CHECK (kind <> 'percent' OR value <= 100)
);
CREATE TRIGGER trg_discount_rules_upd BEFORE UPDATE ON discount_rules FOR EACH ROW EXECUTE FUNCTION touch_updated_at();

-- Partner monthly tiers (Silver / Gold / Platinum) and their rewards.
CREATE TABLE partner_tiers (
  id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  name                TEXT NOT NULL UNIQUE,
  rank                SMALLINT NOT NULL UNIQUE,      -- 1 = lowest
  min_cans_per_month  INTEGER NOT NULL CHECK (min_cans_per_month >= 0),
  consecutive_months  SMALLINT NOT NULL DEFAULT 1 CHECK (consecutive_months >= 1),
  reward_amount       BIGINT NOT NULL DEFAULT 0,     -- paise, paid once per qualifying month
  perks               JSONB NOT NULL DEFAULT '[]',   -- e.g. ["priority_new_customers"]
  is_active           BOOLEAN NOT NULL DEFAULT true,
  updated_at          TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE TRIGGER trg_partner_tiers_upd BEFORE UPDATE ON partner_tiers FOR EACH ROW EXECUTE FUNCTION touch_updated_at();

-- =====================================================================
-- 2. ADMIN USERS + AUDIT
-- =====================================================================
CREATE TABLE admin_roles (
  id           SMALLSERIAL PRIMARY KEY,
  name         TEXT NOT NULL UNIQUE,               -- super_admin, ops, finance, support
  permissions  TEXT[] NOT NULL DEFAULT '{}'        -- e.g. {'settings.write','payouts.approve'}
);

CREATE TABLE admin_users (
  id             UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  email          CITEXT NOT NULL UNIQUE,
  name           TEXT NOT NULL,
  password_hash  TEXT NOT NULL,                    -- argon2id
  totp_secret    TEXT,                             -- encrypted at app layer
  role_id        SMALLINT NOT NULL REFERENCES admin_roles(id),
  is_active      BOOLEAN NOT NULL DEFAULT true,
  last_login_at  TIMESTAMPTZ,
  created_at     TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE audit_log (
  id           BIGSERIAL PRIMARY KEY,
  actor_type   actor_t NOT NULL,
  actor_id     UUID,
  action       TEXT NOT NULL,                      -- e.g. 'subscription.pause'
  entity       TEXT NOT NULL,                      -- table name
  entity_id    TEXT NOT NULL,
  before       JSONB,
  after        JSONB,
  reason       TEXT,
  ip           INET,
  created_at   TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX idx_audit_entity ON audit_log(entity, entity_id);
CREATE INDEX idx_audit_actor  ON audit_log(actor_type, actor_id, created_at DESC);

-- =====================================================================
-- 3. APP USERS, AUTH, PROFILES
-- =====================================================================
CREATE TABLE users (
  id            UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  phone         TEXT NOT NULL UNIQUE CHECK (phone ~ '^\+91[6-9][0-9]{9}$'),
  full_name     TEXT,
  email         CITEXT,
  email_verified BOOLEAN NOT NULL DEFAULT false,
  dob           DATE,
  gender        gender_t NOT NULL DEFAULT 'unspecified',
  photo_url     TEXT,
  language      TEXT NOT NULL DEFAULT 'en' CHECK (language IN ('en','gu','hi')),
  status        user_status NOT NULL DEFAULT 'active',
  deleted_at    TIMESTAMPTZ,
  created_at    TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at    TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE TRIGGER trg_users_upd BEFORE UPDATE ON users FOR EACH ROW EXECUTE FUNCTION touch_updated_at();

-- One phone number can be both a customer and a partner.
CREATE TABLE user_roles (
  user_id     UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  role        app_role NOT NULL,
  granted_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (user_id, role)
);

CREATE TABLE devices (
  id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id         UUID REFERENCES users(id) ON DELETE CASCADE,
  install_id      TEXT NOT NULL UNIQUE,
  platform        TEXT NOT NULL CHECK (platform IN ('android','ios')),
  app_version     TEXT,
  fcm_token       TEXT,
  integrity_ok    BOOLEAN,                         -- last Play Integrity verdict
  blocked         BOOLEAN NOT NULL DEFAULT false,
  last_seen_at    TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE otp_requests (
  id            UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  phone         TEXT NOT NULL,
  code_hash     TEXT NOT NULL,                     -- never store the plain code
  role          app_role NOT NULL,
  device_id     UUID REFERENCES devices(id),
  ip            INET,
  attempts      SMALLINT NOT NULL DEFAULT 0,
  provider_ref  TEXT,
  status        TEXT NOT NULL DEFAULT 'sent' CHECK (status IN ('sent','verified','expired','locked','failed')),
  expires_at    TIMESTAMPTZ NOT NULL,
  created_at    TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX idx_otp_phone_time ON otp_requests(phone, created_at DESC);

CREATE TABLE sessions (
  id                 UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id            UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  device_id          UUID REFERENCES devices(id),
  active_role        app_role NOT NULL,
  refresh_token_hash TEXT NOT NULL UNIQUE,
  expires_at         TIMESTAMPTZ NOT NULL,
  revoked_at         TIMESTAMPTZ,
  created_at         TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX idx_sessions_user ON sessions(user_id) WHERE revoked_at IS NULL;

CREATE TABLE addresses (
  id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id     UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  label       TEXT NOT NULL DEFAULT 'Home',
  line1       TEXT NOT NULL,
  line2       TEXT,
  landmark    TEXT,
  city        TEXT NOT NULL,
  state       TEXT NOT NULL DEFAULT 'Gujarat',
  pincode     TEXT NOT NULL CHECK (pincode ~ '^[1-9][0-9]{5}$'),
  lat         DOUBLE PRECISION NOT NULL CHECK (lat BETWEEN -90 AND 90),
  lng         DOUBLE PRECISION NOT NULL CHECK (lng BETWEEN -180 AND 180),
  floor       SMALLINT NOT NULL DEFAULT 0 CHECK (floor BETWEEN 0 AND 60),
  delivery_note TEXT,
  is_default  BOOLEAN NOT NULL DEFAULT false,
  deleted_at  TIMESTAMPTZ,
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX uq_default_address ON addresses(user_id) WHERE is_default AND deleted_at IS NULL;
CREATE TRIGGER trg_addresses_upd BEFORE UPDATE ON addresses FOR EACH ROW EXECUTE FUNCTION touch_updated_at();

-- Floor -> tier is a rule the admin controls (setting premium_from_floor).
CREATE OR REPLACE FUNCTION tier_for_floor(p_floor SMALLINT) RETURNS floor_tier LANGUAGE sql STABLE AS $$
  SELECT CASE WHEN p_floor >= COALESCE((SELECT (value)::int FROM settings WHERE key='premium_from_floor'), 2)
              THEN 'premium'::floor_tier ELSE 'standard'::floor_tier END
$$;

-- =====================================================================
-- 4. BUSINESS DIRECTORY (customer business profiles)
-- =====================================================================
CREATE TABLE business_categories (
  id          SMALLSERIAL PRIMARY KEY,
  name        TEXT NOT NULL UNIQUE,
  icon        TEXT NOT NULL,
  sort_order  SMALLINT NOT NULL DEFAULT 100,
  is_active   BOOLEAN NOT NULL DEFAULT true
);

CREATE TABLE business_profiles (
  id            UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id       UUID NOT NULL UNIQUE REFERENCES users(id) ON DELETE CASCADE,
  name          TEXT NOT NULL,
  category_id   SMALLINT NOT NULL REFERENCES business_categories(id),
  address_id    UUID REFERENCES addresses(id),
  contact_phone TEXT NOT NULL,
  whatsapp_phone TEXT,
  description   TEXT,
  hours         JSONB NOT NULL DEFAULT '[]',     -- [{"days":"Mon-Sat","open":"09:00","close":"20:00"}]
  logo_url      TEXT,
  is_listed     BOOLEAN NOT NULL DEFAULT false,  -- "Show my business to other customers"
  status        listing_status NOT NULL DEFAULT 'draft',
  views_count   INTEGER NOT NULL DEFAULT 0,
  calls_count   INTEGER NOT NULL DEFAULT 0,
  whatsapp_count INTEGER NOT NULL DEFAULT 0,
  created_at    TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at    TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX idx_business_live ON business_profiles(category_id) WHERE is_listed AND status='live';
CREATE TRIGGER trg_business_upd BEFORE UPDATE ON business_profiles FOR EACH ROW EXECUTE FUNCTION touch_updated_at();

CREATE TABLE business_photos (
  id           UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  business_id  UUID NOT NULL REFERENCES business_profiles(id) ON DELETE CASCADE,
  url          TEXT NOT NULL,
  sort_order   SMALLINT NOT NULL DEFAULT 0
);

CREATE TABLE business_ratings (
  business_id  UUID NOT NULL REFERENCES business_profiles(id) ON DELETE CASCADE,
  user_id      UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  stars        SMALLINT NOT NULL CHECK (stars BETWEEN 1 AND 5),
  created_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (business_id, user_id)
);

CREATE TABLE business_reports (
  id           UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  business_id  UUID NOT NULL REFERENCES business_profiles(id) ON DELETE CASCADE,
  reporter_id  UUID NOT NULL REFERENCES users(id),
  reason       TEXT NOT NULL,
  note         TEXT,
  resolved_by  UUID REFERENCES admin_users(id),
  resolved_at  TIMESTAMPTZ,
  created_at   TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- =====================================================================
-- 5. DELIVERY PARTNERS (fleet owner -> riders -> routes -> vehicles)
-- =====================================================================
CREATE TABLE zones (
  id         UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  name       TEXT NOT NULL,
  city       TEXT NOT NULL,
  polygon    JSONB NOT NULL,                     -- GeoJSON Polygon; PostGIS later if needed
  is_active  BOOLEAN NOT NULL DEFAULT true
);

CREATE TABLE partners (
  id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  owner_user_id   UUID NOT NULL UNIQUE REFERENCES users(id),
  business_name   TEXT NOT NULL,
  code            CITEXT NOT NULL UNIQUE,         -- e.g. JLP0123
  zone_id         UUID REFERENCES zones(id),
  status          partner_status NOT NULL DEFAULT 'pending',
  water_source    TEXT,
  bis_licence_no  TEXT,
  bis_valid_till  DATE,
  last_lab_test   DATE,
  accepting_new   BOOLEAN NOT NULL DEFAULT true,
  daily_capacity  INTEGER,
  rating_avg      NUMERIC(2,1) NOT NULL DEFAULT 0,
  rating_count    INTEGER NOT NULL DEFAULT 0,
  manager_admin_id UUID REFERENCES admin_users(id),  -- "My manager"
  approved_by     UUID REFERENCES admin_users(id),
  approved_at     TIMESTAMPTZ,
  created_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at      TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE TRIGGER trg_partners_upd BEFORE UPDATE ON partners FOR EACH ROW EXECUTE FUNCTION touch_updated_at();

CREATE TABLE vehicles (
  id           UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  partner_id   UUID NOT NULL REFERENCES partners(id) ON DELETE CASCADE,
  reg_number   TEXT NOT NULL UNIQUE,
  model        TEXT,
  kind         TEXT NOT NULL DEFAULT 'three_wheeler',
  is_active    BOOLEAN NOT NULL DEFAULT true
);

CREATE TABLE routes (
  id           UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  partner_id   UUID NOT NULL REFERENCES partners(id) ON DELETE CASCADE,
  name         TEXT NOT NULL,                     -- "Route 12"
  vehicle_id   UUID REFERENCES vehicles(id),
  is_active    BOOLEAN NOT NULL DEFAULT true,
  UNIQUE (partner_id, name)
);

-- Owner and riders. A rider belongs to exactly one partner at a time.
CREATE TABLE partner_members (
  id           UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  partner_id   UUID NOT NULL REFERENCES partners(id) ON DELETE CASCADE,
  user_id      UUID NOT NULL REFERENCES users(id),
  role         member_role NOT NULL,
  code         CITEXT NOT NULL UNIQUE,            -- JLR0456
  route_id     UUID REFERENCES routes(id),
  on_duty      BOOLEAN NOT NULL DEFAULT false,
  is_active    BOOLEAN NOT NULL DEFAULT true,
  joined_at    TIMESTAMPTZ NOT NULL DEFAULT now(),
  left_at      TIMESTAMPTZ
);
CREATE UNIQUE INDEX uq_active_member ON partner_members(user_id) WHERE is_active;
CREATE UNIQUE INDEX uq_one_owner ON partner_members(partner_id) WHERE role='owner' AND is_active;

CREATE TABLE duty_sessions (
  id          BIGSERIAL PRIMARY KEY,
  member_id   UUID NOT NULL REFERENCES partner_members(id),
  started_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  ended_at    TIMESTAMPTZ
);

-- Licence, RC, insurance, PUC, BIS, KYC (PAN/Aadhaar reference only).
CREATE TABLE documents (
  id           UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  partner_id   UUID NOT NULL REFERENCES partners(id) ON DELETE CASCADE,
  vehicle_id   UUID REFERENCES vehicles(id) ON DELETE CASCADE,
  member_id    UUID REFERENCES partner_members(id),
  doc_type     TEXT NOT NULL CHECK (doc_type IN ('driving_licence','rc','insurance','puc','bis_licence','pan','aadhaar_ref','other')),
  number_masked TEXT,
  file_url     TEXT NOT NULL,
  valid_till   DATE,
  status       doc_status NOT NULL DEFAULT 'pending',
  reviewed_by  UUID REFERENCES admin_users(id),
  reviewed_at  TIMESTAMPTZ,
  created_at   TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX idx_documents_expiry ON documents(valid_till) WHERE status='verified';

CREATE TABLE delivery_slots (
  id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  partner_id  UUID NOT NULL REFERENCES partners(id) ON DELETE CASCADE,
  starts      TIME NOT NULL,
  ends        TIME NOT NULL CHECK (ends > starts),
  capacity    INTEGER,
  is_active   BOOLEAN NOT NULL DEFAULT true
);

CREATE TABLE bank_accounts (
  id             UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  partner_id     UUID NOT NULL REFERENCES partners(id) ON DELETE CASCADE,
  holder_name    TEXT NOT NULL,
  bank_name      TEXT NOT NULL,
  account_last4  TEXT NOT NULL CHECK (account_last4 ~ '^[0-9]{4}$'),
  account_token  TEXT NOT NULL,                   -- payout-provider fund account id; never raw number
  ifsc           TEXT NOT NULL CHECK (ifsc ~ '^[A-Z]{4}0[A-Z0-9]{6}$'),
  verified       BOOLEAN NOT NULL DEFAULT false,  -- penny drop
  is_primary     BOOLEAN NOT NULL DEFAULT true,
  payout_blocked_until TIMESTAMPTZ,               -- 24 h after a change
  created_at     TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX uq_primary_bank ON bank_accounts(partner_id) WHERE is_primary;

-- =====================================================================
-- 6. PLANS AND PRICES
-- =====================================================================
-- What plans exist (admin): 11 / 18 / 27 jars, 45 days.
CREATE TABLE plan_catalog (
  id             UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  name           TEXT NOT NULL,
  jar_count      INTEGER NOT NULL CHECK (jar_count > 0),
  validity_days  INTEGER NOT NULL CHECK (validity_days > 0),
  sort_order     SMALLINT NOT NULL DEFAULT 0,
  is_active      BOOLEAN NOT NULL DEFAULT true,
  UNIQUE (jar_count, validity_days)
);

-- What each partner charges (partner proposes, admin approves). Versioned.
CREATE TABLE partner_rates (
  id             UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  partner_id     UUID NOT NULL REFERENCES partners(id) ON DELETE CASCADE,
  plan_id        UUID REFERENCES plan_catalog(id),  -- NULL = bulk per-jar rate
  tier           floor_tier NOT NULL,
  price          BIGINT NOT NULL CHECK (price > 0),
  effective_from DATE NOT NULL DEFAULT CURRENT_DATE,
  effective_to   DATE,
  approved_by    UUID REFERENCES admin_users(id),
  approved_at    TIMESTAMPTZ,
  created_at     TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX uq_partner_rate_open ON partner_rates(partner_id, COALESCE(plan_id,'00000000-0000-0000-0000-000000000000'::uuid), tier)
  WHERE effective_to IS NULL;

-- What JalLink pays partners per delivered can (admin).
CREATE TABLE partner_pay_rates (
  id             UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  tier           floor_tier NOT NULL,
  partner_id     UUID REFERENCES partners(id),      -- NULL = default for everyone
  amount_per_can BIGINT NOT NULL CHECK (amount_per_can > 0),
  effective_from DATE NOT NULL DEFAULT CURRENT_DATE,
  effective_to   DATE,
  created_by     UUID REFERENCES admin_users(id)
);

-- =====================================================================
-- 7. ORDERS, PAYMENTS, SUBSCRIPTIONS
-- =====================================================================
CREATE TABLE orders (
  id                   UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  order_no             TEXT NOT NULL UNIQUE,         -- JL-30121
  user_id              UUID NOT NULL REFERENCES users(id),
  partner_id           UUID NOT NULL REFERENCES partners(id),
  address_id           UUID NOT NULL REFERENCES addresses(id),
  type                 order_type NOT NULL,
  plan_id              UUID REFERENCES plan_catalog(id),
  tier                 floor_tier NOT NULL,
  jar_count            INTEGER NOT NULL CHECK (jar_count > 0),
  -- bill (all paise). Computed and frozen by the server at checkout.
  subtotal             BIGINT NOT NULL CHECK (subtotal >= 0),
  save_mode            save_mode NOT NULL DEFAULT 'none',
  instant_discount_pct NUMERIC(5,2) NOT NULL DEFAULT 0,
  instant_discount     BIGINT NOT NULL DEFAULT 0,
  referrer_user_id     UUID REFERENCES users(id),     -- set when save_mode='referral'
  promo_rule_id        UUID REFERENCES discount_rules(id),
  promo_discount       BIGINT NOT NULL DEFAULT 0,
  credit_used          BIGINT NOT NULL DEFAULT 0,
  total                BIGINT NOT NULL CHECK (total >= 0),
  status               order_status NOT NULL DEFAULT 'created',
  idempotency_key      TEXT NOT NULL UNIQUE,
  created_at           TIMESTAMPTZ NOT NULL DEFAULT now(),
  paid_at              TIMESTAMPTZ,
  CHECK (total = subtotal - instant_discount - promo_discount - credit_used),
  CHECK (save_mode <> 'referral' OR (referrer_user_id IS NOT NULL AND instant_discount = 0)),
  CHECK (referrer_user_id IS NULL OR referrer_user_id <> user_id)
);
CREATE INDEX idx_orders_user ON orders(user_id, created_at DESC);

CREATE TABLE payments (
  id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  order_id            UUID NOT NULL REFERENCES orders(id),
  provider            TEXT NOT NULL DEFAULT 'razorpay',
  provider_order_id   TEXT NOT NULL UNIQUE,
  provider_payment_id TEXT UNIQUE,
  method              TEXT,                         -- upi, card, netbanking, wallet
  amount              BIGINT NOT NULL,
  status              payment_status NOT NULL DEFAULT 'created',
  signature_verified  BOOLEAN NOT NULL DEFAULT false,
  failure_reason      TEXT,
  raw_webhook         JSONB,
  created_at          TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at          TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE TRIGGER trg_payments_upd BEFORE UPDATE ON payments FOR EACH ROW EXECUTE FUNCTION touch_updated_at();

CREATE TABLE refunds (
  id                 UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  payment_id         UUID NOT NULL REFERENCES payments(id),
  amount             BIGINT NOT NULL CHECK (amount > 0),
  reason             TEXT NOT NULL,
  provider_refund_id TEXT UNIQUE,
  status             TEXT NOT NULL DEFAULT 'requested' CHECK (status IN ('requested','processed','failed')),
  created_by_actor   actor_t NOT NULL,
  created_by_id      UUID,
  created_at         TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE invoices (
  id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  invoice_no  TEXT NOT NULL UNIQUE,                 -- sequential per financial year
  order_id    UUID NOT NULL UNIQUE REFERENCES orders(id),
  pdf_url     TEXT,
  gst_amount  BIGINT NOT NULL DEFAULT 0,
  issued_at   TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE subscriptions (
  id             UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id        UUID NOT NULL REFERENCES users(id),
  partner_id     UUID NOT NULL REFERENCES partners(id),
  address_id     UUID NOT NULL REFERENCES addresses(id),
  order_id       UUID NOT NULL UNIQUE REFERENCES orders(id),
  plan_id        UUID NOT NULL REFERENCES plan_catalog(id),
  tier           floor_tier NOT NULL,
  jars_total     INTEGER NOT NULL CHECK (jars_total > 0),
  jars_used      INTEGER NOT NULL DEFAULT 0 CHECK (jars_used >= 0),
  price_paid     BIGINT NOT NULL,
  starts_on      DATE NOT NULL,
  ends_on        DATE NOT NULL,                     -- moves forward when paused
  paused_days_used SMALLINT NOT NULL DEFAULT 0,
  status         sub_status NOT NULL DEFAULT 'pending_payment',
  autopay        BOOLEAN NOT NULL DEFAULT false,
  cancelled_at   TIMESTAMPTZ,
  cancel_reason  TEXT,
  created_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
  CHECK (jars_used <= jars_total),
  CHECK (ends_on >= starts_on)
);
CREATE UNIQUE INDEX uq_one_live_sub ON subscriptions(user_id, address_id) WHERE status IN ('active','paused');
CREATE TRIGGER trg_subscriptions_upd BEFORE UPDATE ON subscriptions FOR EACH ROW EXECUTE FUNCTION touch_updated_at();

CREATE TABLE schedules (
  id                 UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  subscription_id    UUID NOT NULL REFERENCES subscriptions(id) ON DELETE CASCADE,
  frequency          frequency_t NOT NULL,
  weekdays           SMALLINT[] CHECK (weekdays <@ ARRAY[1,2,3,4,5,6,7]::smallint[]),  -- ISO, Mon=1
  jars_per_delivery  SMALLINT NOT NULL DEFAULT 1 CHECK (jars_per_delivery BETWEEN 1 AND 5),
  slot_id            UUID NOT NULL REFERENCES delivery_slots(id),
  route_id           UUID REFERENCES routes(id),       -- assigned by the fleet owner
  effective_from     DATE NOT NULL,
  effective_to       DATE,
  created_at         TIMESTAMPTZ NOT NULL DEFAULT now(),
  CHECK (frequency <> 'weekdays' OR cardinality(weekdays) > 0)
);

CREATE TABLE subscription_pauses (
  id               UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  subscription_id  UUID NOT NULL REFERENCES subscriptions(id) ON DELETE CASCADE,
  from_date        DATE NOT NULL,
  to_date          DATE NOT NULL CHECK (to_date >= from_date),
  reason           TEXT,
  actor            actor_t NOT NULL,
  actor_id         UUID,
  cancelled_at     TIMESTAMPTZ,
  created_at       TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- =====================================================================
-- 8. DELIVERIES (one row per customer per day) + PROOF + ISSUES
-- =====================================================================
CREATE TABLE deliveries (
  id                 UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  subscription_id    UUID REFERENCES subscriptions(id),
  order_id           UUID REFERENCES orders(id),         -- bulk orders
  user_id            UUID NOT NULL REFERENCES users(id),
  partner_id         UUID NOT NULL REFERENCES partners(id),
  member_id          UUID REFERENCES partner_members(id), -- rider doing it
  route_id           UUID REFERENCES routes(id),
  address_id         UUID NOT NULL REFERENCES addresses(id),
  delivery_date      DATE NOT NULL,
  slot_id            UUID REFERENCES delivery_slots(id),
  stop_order         SMALLINT,
  tier               floor_tier NOT NULL,
  jars               SMALLINT NOT NULL CHECK (jars > 0),
  empties_collected  SMALLINT,
  status             delivery_status NOT NULL DEFAULT 'scheduled',
  handover_code_hash TEXT NOT NULL,                       -- 4-digit code, hashed
  qr_nonce           TEXT NOT NULL UNIQUE,                -- single-use QR payload
  proof              proof_method,
  proof_photo_url    TEXT,
  proof_lat          DOUBLE PRECISION,
  proof_lng          DOUBLE PRECISION,
  out_at             TIMESTAMPTZ,
  delivered_at       TIMESTAMPTZ,
  issue_window_ends_at TIMESTAMPTZ,
  skipped_by         actor_t,
  created_at         TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at         TIMESTAMPTZ NOT NULL DEFAULT now(),
  CHECK (subscription_id IS NOT NULL OR order_id IS NOT NULL),
  CHECK (status NOT IN ('delivered','completed','issue') OR (delivered_at IS NOT NULL AND proof IS NOT NULL))
);
CREATE UNIQUE INDEX uq_delivery_per_day ON deliveries(subscription_id, delivery_date) WHERE subscription_id IS NOT NULL;
CREATE INDEX idx_deliveries_round ON deliveries(partner_id, delivery_date, route_id, stop_order);
CREATE INDEX idx_deliveries_user  ON deliveries(user_id, delivery_date DESC);
CREATE INDEX idx_deliveries_window ON deliveries(issue_window_ends_at) WHERE status='delivered';
CREATE TRIGGER trg_deliveries_upd BEFORE UPDATE ON deliveries FOR EACH ROW EXECUTE FUNCTION touch_updated_at();

-- Every state change, for disputes and the admin timeline.
CREATE TABLE delivery_events (
  id           BIGSERIAL PRIMARY KEY,
  delivery_id  UUID NOT NULL REFERENCES deliveries(id) ON DELETE CASCADE,
  from_status  delivery_status,
  to_status    delivery_status NOT NULL,
  actor        actor_t NOT NULL,
  actor_id     UUID,
  lat          DOUBLE PRECISION,
  lng          DOUBLE PRECISION,
  note         TEXT,
  created_at   TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX idx_delivery_events ON delivery_events(delivery_id, created_at);

-- Fleet owner moving today's deliveries between riders.
CREATE TABLE delivery_reassignments (
  id             BIGSERIAL PRIMARY KEY,
  delivery_id    UUID NOT NULL REFERENCES deliveries(id),
  from_member_id UUID REFERENCES partner_members(id),
  to_member_id   UUID NOT NULL REFERENCES partner_members(id),
  by_member_id   UUID NOT NULL REFERENCES partner_members(id),
  created_at     TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE tickets (
  id             UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  ticket_no      TEXT NOT NULL UNIQUE,              -- JL-2058
  delivery_id    UUID REFERENCES deliveries(id),
  user_id        UUID NOT NULL REFERENCES users(id),
  partner_id     UUID REFERENCES partners(id),
  reasons        TEXT[] NOT NULL CHECK (cardinality(reasons) > 0),
  note           TEXT,
  photo_urls     TEXT[] NOT NULL DEFAULT '{}',
  status         ticket_status NOT NULL DEFAULT 'open',
  resolution     ticket_resolution,
  refund_id      UUID REFERENCES refunds(id),
  partner_due_at TIMESTAMPTZ,                       -- auto-escalate after this
  resolved_by_admin UUID REFERENCES admin_users(id),
  created_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
  resolved_at    TIMESTAMPTZ
);
CREATE INDEX idx_tickets_open ON tickets(status, created_at) WHERE status IN ('open','partner_responded','escalated');

CREATE TABLE ticket_messages (
  id          BIGSERIAL PRIMARY KEY,
  ticket_id   UUID NOT NULL REFERENCES tickets(id) ON DELETE CASCADE,
  actor       actor_t NOT NULL,
  actor_id    UUID,
  body        TEXT NOT NULL,
  photo_urls  TEXT[] NOT NULL DEFAULT '{}',
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE partner_ratings (
  partner_id   UUID NOT NULL REFERENCES partners(id),
  user_id      UUID NOT NULL REFERENCES users(id),
  stars        SMALLINT NOT NULL CHECK (stars BETWEEN 1 AND 5),
  comment      TEXT,
  created_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (partner_id, user_id)
);

-- =====================================================================
-- 9. CUSTOMER REFERRALS  (GIVE 3 / TAKE 10, 5% credit, accept/decline)
-- =====================================================================
-- Each user's code and slot limits. Limits copy the settings at creation,
-- so the admin can raise a single user's limit without changing the rule.
CREATE TABLE referral_accounts (
  user_id      UUID PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
  code         CITEXT NOT NULL UNIQUE,               -- JAL-AARAV7
  give_limit   SMALLINT NOT NULL CHECK (give_limit >= 0),
  take_limit   SMALLINT NOT NULL CHECK (take_limit >= 0),
  created_at   TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Invites need the receiver's acceptance before they can be used.
CREATE TABLE referral_invites (
  id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  from_user_id    UUID NOT NULL REFERENCES users(id),
  to_phone        TEXT NOT NULL,
  to_user_id      UUID REFERENCES users(id),          -- filled when they join / match
  slot_no         SMALLINT NOT NULL,                  -- which give slot is held
  channel         TEXT NOT NULL CHECK (channel IN ('app','whatsapp','sms','share','code')),
  status          invite_status NOT NULL DEFAULT 'pending',
  expires_at      TIMESTAMPTZ NOT NULL,
  responded_at    TIMESTAMPTZ,
  created_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
  CHECK (to_user_id IS NULL OR to_user_id <> from_user_id)
);
-- A give slot can be held by only one pending/accepted invite.
CREATE UNIQUE INDEX uq_invite_slot ON referral_invites(from_user_id, slot_no) WHERE status IN ('pending','accepted');
CREATE UNIQUE INDEX uq_invite_pair ON referral_invites(from_user_id, to_phone) WHERE status IN ('pending','accepted');

-- Created at payment when a buyer picks "support" mode.
-- Consumes 1 GIVE slot of the referrer and 1 TAKE slot of the buyer.
CREATE TABLE referral_uses (
  id                 UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  order_id           UUID NOT NULL UNIQUE REFERENCES orders(id),
  referrer_user_id   UUID NOT NULL REFERENCES users(id),
  buyer_user_id      UUID NOT NULL REFERENCES users(id),
  invite_id          UUID REFERENCES referral_invites(id),
  referral_pct       NUMERIC(5,2) NOT NULL,           -- copied from settings at the time
  base_amount        BIGINT NOT NULL,
  credit_amount      BIGINT NOT NULL CHECK (credit_amount >= 0),
  reversed_at        TIMESTAMPTZ,
  created_at         TIMESTAMPTZ NOT NULL DEFAULT now(),
  CHECK (referrer_user_id <> buyer_user_id)
);
CREATE INDEX idx_ref_uses_referrer ON referral_uses(referrer_user_id) WHERE reversed_at IS NULL;
CREATE INDEX idx_ref_uses_buyer    ON referral_uses(buyer_user_id)    WHERE reversed_at IS NULL;

-- Append-only customer credit ledger. Balance = sum(amount) of available rows.
CREATE TABLE credit_ledger (
  id               BIGSERIAL PRIMARY KEY,
  user_id          UUID NOT NULL REFERENCES users(id),
  entry_type       credit_entry_t NOT NULL,
  state            credit_state NOT NULL,
  amount           BIGINT NOT NULL CHECK (amount <> 0),   -- + earned, - used/reversed
  referral_use_id  UUID REFERENCES referral_uses(id),
  order_id         UUID REFERENCES orders(id),
  available_at     TIMESTAMPTZ,                           -- pending → available after first delivery
  expires_at       TIMESTAMPTZ,
  note             TEXT,
  created_by_actor actor_t NOT NULL DEFAULT 'system',
  created_by_id    UUID,
  created_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
  CHECK ((entry_type IN ('earned','adjustment') AND amount > 0) OR (entry_type IN ('used','reversed','expired') AND amount < 0) OR entry_type='adjustment')
);
CREATE INDEX idx_credit_user ON credit_ledger(user_id, created_at DESC);

-- =====================================================================
-- 10. PARTNER MONEY  (wallet ledger, payouts, partner referrals, tiers)
-- =====================================================================
CREATE TABLE partner_ledger (
  id               BIGSERIAL PRIMARY KEY,
  partner_id       UUID NOT NULL REFERENCES partners(id),
  entry_type       ledger_entry_t NOT NULL,
  state            ledger_state NOT NULL,
  amount           BIGINT NOT NULL CHECK (amount <> 0),
  delivery_id      UUID REFERENCES deliveries(id),
  member_id        UUID REFERENCES partner_members(id),   -- which rider earned it
  ticket_id        UUID REFERENCES tickets(id),
  payout_id        UUID,                                  -- FK added below
  available_at     TIMESTAMPTZ,                           -- end of issue window
  note             TEXT,
  created_by_actor actor_t NOT NULL DEFAULT 'system',
  created_by_id    UUID,
  created_at       TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX uq_one_earning_per_delivery ON partner_ledger(delivery_id) WHERE entry_type='earning';
CREATE INDEX idx_pledger_partner ON partner_ledger(partner_id, created_at DESC);
CREATE INDEX idx_pledger_release ON partner_ledger(available_at) WHERE state='processing';

CREATE TABLE payouts (
  id               UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  partner_id       UUID NOT NULL REFERENCES partners(id),
  bank_account_id  UUID NOT NULL REFERENCES bank_accounts(id),
  amount           BIGINT NOT NULL CHECK (amount > 0),
  tds_amount       BIGINT NOT NULL DEFAULT 0,
  status           payout_status NOT NULL DEFAULT 'requested',
  provider_ref     TEXT UNIQUE,
  failure_reason   TEXT,
  idempotency_key  TEXT NOT NULL UNIQUE,
  requested_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
  completed_at     TIMESTAMPTZ
);
ALTER TABLE partner_ledger ADD CONSTRAINT fk_pledger_payout FOREIGN KEY (payout_id) REFERENCES payouts(id);

-- Partner-refers-partner (₹1,000 after N eligible days).
CREATE TABLE partner_referrals (
  id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  referrer_partner_id UUID NOT NULL REFERENCES partners(id),
  referee_partner_id  UUID NOT NULL UNIQUE REFERENCES partners(id),
  eligible_days       SMALLINT NOT NULL DEFAULT 0,
  required_days       SMALLINT NOT NULL,              -- copied from settings
  deadline            DATE NOT NULL,
  status              TEXT NOT NULL DEFAULT 'in_progress' CHECK (status IN ('in_progress','bonus_paid','not_eligible')),
  bonus_ledger_id     BIGINT REFERENCES partner_ledger(id),
  created_at          TIMESTAMPTZ NOT NULL DEFAULT now(),
  CHECK (referrer_partner_id <> referee_partner_id)
);

CREATE TABLE partner_daily_stats (
  partner_id    UUID NOT NULL REFERENCES partners(id),
  member_id     UUID REFERENCES partner_members(id),
  day           DATE NOT NULL,
  cans_assigned INTEGER NOT NULL DEFAULT 0,
  cans_done     INTEGER NOT NULL DEFAULT 0,
  open_issues   INTEGER NOT NULL DEFAULT 0,
  was_on_duty   BOOLEAN NOT NULL DEFAULT false,
  is_eligible_day BOOLEAN NOT NULL DEFAULT false,
  PRIMARY KEY (partner_id, day, member_id)
);

CREATE TABLE partner_tier_history (
  partner_id    UUID NOT NULL REFERENCES partners(id),
  month         DATE NOT NULL CHECK (EXTRACT(DAY FROM month) = 1),
  cans_done     INTEGER NOT NULL,
  tier_id       UUID NOT NULL REFERENCES partner_tiers(id),
  reward_ledger_id BIGINT REFERENCES partner_ledger(id),
  computed_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (partner_id, month)
);

-- =====================================================================
-- 11. NOTIFICATIONS
-- =====================================================================
CREATE TABLE notifications (
  id          BIGSERIAL PRIMARY KEY,
  user_id     UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  category    TEXT NOT NULL CHECK (category IN ('delivery','plan','referral','offer','partner','system')),
  title       TEXT NOT NULL,
  body        TEXT NOT NULL,
  deep_link   TEXT,
  read_at     TIMESTAMPTZ,
  sent_at     TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX idx_notifications_user ON notifications(user_id, sent_at DESC);

CREATE TABLE notification_prefs (
  user_id   UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  category  TEXT NOT NULL,
  enabled   BOOLEAN NOT NULL DEFAULT true,
  PRIMARY KEY (user_id, category)
);

CREATE TABLE broadcasts (
  id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  title       TEXT NOT NULL,
  body        TEXT NOT NULL,
  audience    JSONB NOT NULL,                       -- {"role":"customer","zone_id":"..."}
  sent_count  INTEGER NOT NULL DEFAULT 0,
  created_by  UUID NOT NULL REFERENCES admin_users(id),
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- =====================================================================
-- 12. VIEWS the apps and admin read
-- =====================================================================
CREATE VIEW v_credit_balance AS
SELECT u.id AS user_id,
       COALESCE(SUM(c.amount) FILTER (WHERE c.state='available'), 0)                    AS available,
       COALESCE(SUM(c.amount) FILTER (WHERE c.state='pending'), 0)                      AS pending,
       COALESCE(SUM(c.amount) FILTER (WHERE c.entry_type='earned' AND c.state<>'void'), 0) AS earned_total,
       -COALESCE(SUM(c.amount) FILTER (WHERE c.entry_type='used'), 0)                    AS used_total
FROM users u LEFT JOIN credit_ledger c ON c.user_id = u.id
GROUP BY u.id;

CREATE VIEW v_referral_slots AS
SELECT ra.user_id, ra.code, ra.give_limit, ra.take_limit,
       (SELECT count(*) FROM referral_uses r WHERE r.referrer_user_id = ra.user_id AND r.reversed_at IS NULL) AS give_used,
       (SELECT count(*) FROM referral_invites i WHERE i.from_user_id = ra.user_id AND i.status='pending')    AS give_held,
       (SELECT count(*) FROM referral_uses r WHERE r.buyer_user_id = ra.user_id AND r.reversed_at IS NULL)    AS take_used
FROM referral_accounts ra;

CREATE VIEW v_partner_wallet AS
SELECT p.id AS partner_id,
       COALESCE(SUM(l.amount) FILTER (WHERE l.state='available'), 0)  AS available,
       COALESCE(SUM(l.amount) FILTER (WHERE l.state='processing'), 0) AS processing,
       COALESCE(SUM(l.amount) FILTER (WHERE l.state='held'), 0)       AS held
FROM partners p LEFT JOIN partner_ledger l ON l.partner_id = p.id
GROUP BY p.id;

-- Fleet owner "Team today" (one row per rider).
CREATE VIEW v_team_today AS
SELECT m.partner_id, m.id AS member_id, u.full_name, m.role, r.name AS route_name, v.reg_number,
       count(d.*) FILTER (WHERE d.status <> 'skipped' AND d.status <> 'cancelled')            AS cans_assigned_stops,
       COALESCE(SUM(d.jars) FILTER (WHERE d.status NOT IN ('skipped','cancelled')), 0)        AS cans_assigned,
       COALESCE(SUM(d.jars) FILTER (WHERE d.status IN ('delivered','completed','issue')), 0)  AS cans_delivered
FROM partner_members m
JOIN users u ON u.id = m.user_id
LEFT JOIN routes r ON r.id = m.route_id
LEFT JOIN vehicles v ON v.id = r.vehicle_id
LEFT JOIN deliveries d ON d.member_id = m.id AND d.delivery_date = CURRENT_DATE
WHERE m.is_active
GROUP BY m.partner_id, m.id, u.full_name, m.role, r.name, v.reg_number;

-- Public business directory (only opted-in, live listings).
CREATE VIEW v_business_directory AS
SELECT b.id, b.name, c.name AS category, b.contact_phone, b.whatsapp_phone, b.description, b.hours,
       a.line1, a.city, a.lat, a.lng,
       COALESCE(ROUND(AVG(r.stars)::numeric,1),0) AS rating, count(r.*) AS rating_count
FROM business_profiles b
JOIN business_categories c ON c.id = b.category_id
LEFT JOIN addresses a ON a.id = b.address_id
LEFT JOIN business_ratings r ON r.business_id = b.id
WHERE b.is_listed AND b.status='live'
GROUP BY b.id, c.name, a.line1, a.city, a.lat, a.lng;
