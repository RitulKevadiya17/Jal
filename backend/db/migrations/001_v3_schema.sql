-- JalLink v3 schema. Money is in paise (integer). Dates are IST calendar dates.
-- No demo data: only settings defaults are inserted (in 002).

CREATE TABLE settings (
  key        TEXT PRIMARY KEY,
  value      JSONB NOT NULL,
  label      TEXT NOT NULL DEFAULT '',
  grp        TEXT NOT NULL DEFAULT 'general',
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_by UUID
);

CREATE TABLE managers (
  id         UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  name       TEXT NOT NULL,
  phone      TEXT NOT NULL UNIQUE,
  city       TEXT NOT NULL DEFAULT 'Surat',
  hours      TEXT NOT NULL DEFAULT 'Mon–Sat, 9 AM – 7 PM',
  active     BOOLEAN NOT NULL DEFAULT true,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE users (
  id               UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  phone            TEXT NOT NULL UNIQUE,
  name             TEXT,
  email            TEXT,
  status           TEXT NOT NULL DEFAULT 'active' CHECK (status IN ('active','deleted')),
  emergency_phone  TEXT,
  manager_id       UUID REFERENCES managers(id),
  manager_linked_at TIMESTAMPTZ,
  manager_linked_by TEXT,                         -- 'user' | 'admin'
  created_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
  deleted_at       TIMESTAMPTZ
);

CREATE TABLE otp_codes (
  id         BIGSERIAL PRIMARY KEY,
  phone      TEXT NOT NULL,
  code_hash  TEXT NOT NULL,
  purpose    TEXT NOT NULL DEFAULT 'app',         -- app | admin
  attempts   INT NOT NULL DEFAULT 0,
  expires_at TIMESTAMPTZ NOT NULL,
  used_at    TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX ON otp_codes(phone, created_at DESC);

CREATE TABLE devices (
  user_id    UUID NOT NULL REFERENCES users(id),
  token      TEXT NOT NULL,
  platform   TEXT NOT NULL DEFAULT 'android',
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (user_id, token)
);

-- ------------------------------------------------------------ customers
CREATE TABLE customers (
  user_id     UUID PRIMARY KEY REFERENCES users(id),
  mode        TEXT CHECK (mode IN ('direct','benefits')),   -- chosen once, at the first plan
  mode_set_at TIMESTAMPTZ,
  lat         DOUBLE PRECISION,
  lng         DOUBLE PRECISION,
  society     TEXT,
  flat        TEXT,
  landmark    TEXT,
  area        TEXT,
  city        TEXT,
  pincode     TEXT,
  floor       SMALLINT NOT NULL DEFAULT 0,
  has_lift    BOOLEAN NOT NULL DEFAULT false,
  notify      JSONB NOT NULL DEFAULT '{"reminder":true,"plan":true,"levels":true,"news":false}',
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE waitlist (
  id         UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id    UUID NOT NULL REFERENCES users(id),
  lat        DOUBLE PRECISION NOT NULL,
  lng        DOUBLE PRECISION NOT NULL,
  pincode    TEXT,
  area       TEXT,
  notified_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (user_id)
);

-- ------------------------------------------------------------ partners
CREATE TABLE partners (
  id               UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  code             TEXT NOT NULL UNIQUE,                      -- JL-P0042
  owner_id         UUID NOT NULL UNIQUE REFERENCES users(id),
  business_name    TEXT NOT NULL,
  water_source     TEXT,
  status           TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending','approved','suspended','closed')),
  rules_agreed_at  TIMESTAMPTZ NOT NULL,
  slots            TEXT[] NOT NULL DEFAULT '{}',              -- slot codes offered
  accepting        BOOLEAN NOT NULL DEFAULT true,
  extra_deliveries BOOLEAN NOT NULL DEFAULT false,
  lifetime_bottles INT NOT NULL DEFAULT 0,
  stage            TEXT NOT NULL DEFAULT 'silver',
  bank_holder      TEXT,
  bank_account_enc TEXT,                                      -- encrypted full number
  bank_last4       TEXT,
  bank_ifsc        TEXT,
  pan_enc          TEXT,
  bank_verified_at TIMESTAMPTZ,
  payout_ref       TEXT,                                      -- payout service fund account id
  referred_by_partner UUID REFERENCES partners(id),
  referred_by_user UUID REFERENCES users(id),
  approved_at      TIMESTAMPTZ,
  suspended_reason TEXT,
  created_at       TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE SEQUENCE partner_code_seq START 1;

CREATE TABLE partner_members (
  id         UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  partner_id UUID NOT NULL REFERENCES partners(id),
  user_id    UUID REFERENCES users(id),                       -- null until they log in
  phone      TEXT NOT NULL,
  name       TEXT NOT NULL,
  role       TEXT NOT NULL CHECK (role IN ('owner','member')),
  route_no   SMALLINT NOT NULL DEFAULT 1,
  on_duty    BOOLEAN NOT NULL DEFAULT false,
  status     TEXT NOT NULL DEFAULT 'invited' CHECK (status IN ('invited','active','removed')),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX ON partner_members(phone) WHERE status <> 'removed';

CREATE TABLE areas (
  id           UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  partner_id   UUID NOT NULL REFERENCES partners(id),
  kind         TEXT NOT NULL CHECK (kind IN ('circle','pincode','area')),
  name         TEXT NOT NULL,
  center_lat   DOUBLE PRECISION,
  center_lng   DOUBLE PRECISION,
  radius_m     INT,
  pincode      TEXT,
  area_name    TEXT,
  price_normal INT NOT NULL CHECK (price_normal > 0),
  price_upper  INT NOT NULL CHECK (price_upper > 0),
  active       BOOLEAN NOT NULL DEFAULT true,
  created_at   TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX ON areas(partner_id) WHERE active;

CREATE TABLE leaves (
  id         UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  partner_id UUID NOT NULL REFERENCES partners(id),
  member_id  UUID NOT NULL REFERENCES partner_members(id),
  cover_member_id UUID REFERENCES partner_members(id),       -- null = split by route
  from_date  DATE NOT NULL,
  to_date    DATE NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- ------------------------------------------------------------ plans and deliveries
CREATE TABLE plans (
  id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  customer_id     UUID NOT NULL REFERENCES users(id),
  partner_id      UUID NOT NULL REFERENCES partners(id),
  area_id         UUID NOT NULL REFERENCES areas(id),
  member_id       UUID REFERENCES partner_members(id),       -- who delivers
  bottles         INT NOT NULL CHECK (bottles > 0),
  schedule        TEXT NOT NULL CHECK (schedule IN ('daily','alternate','weekdays')),
  weekdays        SMALLINT[] NOT NULL DEFAULT '{}',           -- 1=Mon..7=Sun
  per_delivery    SMALLINT NOT NULL DEFAULT 1,
  slot            TEXT NOT NULL,
  price           INT NOT NULL,                                -- per bottle, paise
  mode            TEXT NOT NULL CHECK (mode IN ('direct','benefits')),
  start_date      DATE NOT NULL,
  valid_days      INT NOT NULL,
  valid_till      DATE NOT NULL,
  pause_days_used INT NOT NULL DEFAULT 0,
  bottles_used    INT NOT NULL DEFAULT 0,
  status          TEXT NOT NULL CHECK (status IN ('requested','active','ended','declined','expired','cancelled')),
  renews          BOOLEAN NOT NULL DEFAULT true,               -- false after "stop after this plan"
  renewal_of      UUID REFERENCES plans(id),
  request_expires_at TIMESTAMPTZ,
  accepted_at     TIMESTAMPTZ,
  ended_at        TIMESTAMPTZ,
  end_reason      TEXT,
  created_at      TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX ON plans(customer_id, created_at DESC);
CREATE INDEX ON plans(partner_id, status);

CREATE TABLE day_changes (                                     -- customer overrides for a date
  plan_id    UUID NOT NULL REFERENCES plans(id),
  date       DATE NOT NULL,
  bottles    SMALLINT NOT NULL CHECK (bottles >= 0),           -- 0 = skip
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (plan_id, date)
);

CREATE TABLE pauses (
  id         UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  plan_id    UUID NOT NULL REFERENCES plans(id),
  from_date  DATE NOT NULL,
  days       INT NOT NULL CHECK (days > 0),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE bulk_orders (
  id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  customer_id UUID NOT NULL REFERENCES users(id),
  partner_id  UUID NOT NULL REFERENCES partners(id),
  area_id     UUID NOT NULL REFERENCES areas(id),
  bottles     INT NOT NULL CHECK (bottles > 0),
  date        DATE NOT NULL,
  slot        TEXT NOT NULL,
  price       INT NOT NULL,
  status      TEXT NOT NULL CHECK (status IN ('requested','accepted','declined','expired','delivered','cancelled')),
  request_expires_at TIMESTAMPTZ,
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE deliveries (
  id           UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  plan_id      UUID REFERENCES plans(id),
  bulk_id      UUID REFERENCES bulk_orders(id),
  customer_id  UUID NOT NULL REFERENCES users(id),
  partner_id   UUID NOT NULL REFERENCES partners(id),         -- who is paid (may differ after a move)
  member_id    UUID REFERENCES partner_members(id),
  date         DATE NOT NULL,
  slot         TEXT NOT NULL,
  bottles      SMALLINT NOT NULL,
  price        INT NOT NULL,                                   -- per bottle paid to partner
  status       TEXT NOT NULL DEFAULT 'scheduled' CHECK (status IN ('scheduled','delivered','missed','disputed','cancelled')),
  delivered_at TIMESTAMPTZ,
  delivered_by UUID REFERENCES partner_members(id),
  lat          DOUBLE PRECISION,
  lng          DOUBLE PRECISION,
  report_until TIMESTAMPTZ,
  extra        BOOLEAN NOT NULL DEFAULT false,                 -- given by JalLink from another partner
  created_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
  CHECK ((plan_id IS NULL) <> (bulk_id IS NULL))
);
CREATE UNIQUE INDEX ON deliveries(plan_id, date) WHERE plan_id IS NOT NULL;
CREATE INDEX ON deliveries(partner_id, date);
CREATE INDEX ON deliveries(customer_id, date DESC);

CREATE TABLE disputes (
  id           UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  delivery_id  UUID NOT NULL UNIQUE REFERENCES deliveries(id),
  customer_id  UUID NOT NULL REFERENCES users(id),
  partner_id   UUID NOT NULL REFERENCES partners(id),
  reason       TEXT NOT NULL,
  details      TEXT,
  partner_reply TEXT,                                          -- will_deliver | did_deliver
  status       TEXT NOT NULL DEFAULT 'open' CHECK (status IN ('open','redelivered','customer_right','partner_right')),
  resolved_by  UUID,
  resolved_at  TIMESTAMPTZ,
  created_at   TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE moves (                                           -- JalLink moves a partner's deliveries to another
  id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  from_partner UUID NOT NULL REFERENCES partners(id),
  to_partner  UUID NOT NULL REFERENCES partners(id),
  plan_id     UUID REFERENCES plans(id),                       -- null = all of from_partner's plans
  from_date   DATE NOT NULL,
  to_date     DATE,                                            -- null = permanent
  reason      TEXT,
  admin_id    UUID,
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- ------------------------------------------------------------ money
CREATE TABLE payments (
  id           UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  customer_id  UUID NOT NULL REFERENCES users(id),
  plan_id      UUID REFERENCES plans(id),
  bulk_id      UUID REFERENCES bulk_orders(id),
  base         INT NOT NULL,              -- bottles × price
  extra        INT NOT NULL DEFAULT 0,    -- JalLink Benefits share
  fee          INT NOT NULL DEFAULT 0,
  credit_used  INT NOT NULL DEFAULT 0,
  amount       INT NOT NULL,              -- charged to customer
  status       TEXT NOT NULL CHECK (status IN ('created','held','captured','released','failed')),
  gateway      TEXT NOT NULL DEFAULT 'test',
  gateway_order TEXT,
  gateway_payment TEXT,
  created_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
  captured_at  TIMESTAMPTZ
);

CREATE TABLE credit_ledger (                -- customer level credit
  id          BIGSERIAL PRIMARY KEY,
  customer_id UUID NOT NULL REFERENCES users(id),
  amount      INT NOT NULL,                 -- + earned, − used
  kind        TEXT NOT NULL CHECK (kind IN ('level','used','returned','adjust')),
  level_id    UUID,
  payment_id  UUID,
  note        TEXT,
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX ON credit_ledger(customer_id);

CREATE TABLE levels (
  id           UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  giver_id     UUID NOT NULL REFERENCES users(id),
  receiver_id  UUID NOT NULL REFERENCES users(id),
  asked_by     TEXT NOT NULL CHECK (asked_by IN ('giver','receiver')),
  status       TEXT NOT NULL CHECK (status IN ('pending','active','declined','cancelled','ended')),
  sender_plan_id UUID REFERENCES plans(id),  -- pending ends when this plan ends
  created_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
  accepted_at  TIMESTAMPTZ,
  ended_at     TIMESTAMPTZ,
  end_reason   TEXT,
  CHECK (giver_id <> receiver_id)
);
CREATE UNIQUE INDEX ON levels(giver_id, receiver_id) WHERE status IN ('pending','active');

CREATE TABLE wallet_ledger (                -- partner wallet (owner gets everything)
  id          BIGSERIAL PRIMARY KEY,
  partner_id  UUID NOT NULL REFERENCES partners(id),
  amount      INT NOT NULL,
  kind        TEXT NOT NULL CHECK (kind IN ('delivery','stage_bonus','referral_bonus','withdrawal','withdrawal_return','adjust')),
  delivery_id UUID REFERENCES deliveries(id),
  member_id   UUID REFERENCES partner_members(id),
  ref         TEXT,
  available_at TIMESTAMPTZ,                -- null = on hold
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX ON wallet_ledger(partner_id);
CREATE UNIQUE INDEX ON wallet_ledger(delivery_id) WHERE kind = 'delivery';

CREATE TABLE withdrawals (
  id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  partner_id  UUID NOT NULL REFERENCES partners(id),
  amount      INT NOT NULL CHECK (amount > 0),
  status      TEXT NOT NULL CHECK (status IN ('requested','sent','failed')),
  utr         TEXT,
  gateway_ref TEXT,
  requested_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  sent_at     TIMESTAMPTZ,
  note        TEXT
);

CREATE TABLE stage_events (
  id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  partner_id  UUID NOT NULL REFERENCES partners(id),
  stage       TEXT NOT NULL,
  bottles     INT NOT NULL,
  reward      INT NOT NULL DEFAULT 0,       -- paise; 0 for the arranged benefit
  status      TEXT NOT NULL CHECK (status IN ('to_pay','paid','to_arrange','arranged')),
  seen        BOOLEAN NOT NULL DEFAULT false,
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  done_at     TIMESTAMPTZ,
  UNIQUE (partner_id, stage)
);

CREATE TABLE partner_referrals (
  id            UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  referrer_partner UUID NOT NULL REFERENCES partners(id),
  referrer_user UUID NOT NULL REFERENCES users(id),           -- owner or team member who shared
  referred_partner UUID NOT NULL UNIQUE REFERENCES partners(id),
  status        TEXT NOT NULL DEFAULT 'tracking' CHECK (status IN ('tracking','qualified','paid','failed')),
  created_at    TIMESTAMPTZ NOT NULL DEFAULT now(),
  paid_at       TIMESTAMPTZ
);

-- ------------------------------------------------------------ messages
CREATE TABLE notifications (
  id         BIGSERIAL PRIMARY KEY,
  user_id    UUID NOT NULL REFERENCES users(id),
  kind       TEXT NOT NULL,
  title      TEXT NOT NULL,
  body       TEXT NOT NULL,
  data       JSONB NOT NULL DEFAULT '{}',
  sms        BOOLEAN NOT NULL DEFAULT false,
  read_at    TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX ON notifications(user_id, created_at DESC);

CREATE TABLE support_requests (
  id         UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id    UUID NOT NULL REFERENCES users(id),
  kind       TEXT NOT NULL,              -- report_partner | move_address | change_mode | other
  message    TEXT,
  status     TEXT NOT NULL DEFAULT 'open' CHECK (status IN ('open','closed')),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  closed_at  TIMESTAMPTZ
);

-- ------------------------------------------------------------ admin
CREATE TABLE admin_users (
  id         UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  phone      TEXT NOT NULL UNIQUE,
  name       TEXT NOT NULL,
  role       TEXT NOT NULL CHECK (role IN ('owner','operations','finance','manager')),
  manager_id UUID REFERENCES managers(id),
  active     BOOLEAN NOT NULL DEFAULT true,
  last_seen  TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE audit_log (
  id        BIGSERIAL PRIMARY KEY,
  admin_id  UUID,
  action    TEXT NOT NULL,
  entity    TEXT NOT NULL,
  entity_id TEXT,
  detail    JSONB NOT NULL DEFAULT '{}',
  at        TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE job_runs (
  name    TEXT PRIMARY KEY,
  last_at TIMESTAMPTZ NOT NULL
);
