-- 31 December 2026 specification (Hardik): one plan with a ₹100 platform fee (GST included),
-- customer referral by code (1 free bottle per friend's renewal, 15 friends), free bottles worth ₹25,
-- partner Today/Tomorrow availability, location check on delivery, delivery code and live bulk orders,
-- partner documents, notices and penalties, ₹30/day platform charge from Gold, Business Contact
-- directory, Home advertisements, help tickets. The old 15% / levels scheme is switched off.

-- ------------------------------------------------------------ settings
INSERT INTO settings(key, value, label, grp) VALUES
 ('free_bottle_value_paise', '2500', 'Value of one free bottle at renewal', 'money'),
 ('customer_ref_max',        '15', 'Friends a customer can invite', 'customers'),
 ('geofence_m',              '100', 'Confirm delivery only within (metres)', 'service'),
 ('live_own_minutes',        '10', 'Live order: minutes for the own partner', 'service'),
 ('live_radius_km',          '3', 'Live order: nearby partners within (km)', 'service'),
 ('penalty_paise',           '50000', 'Penalty per proven incident (after the first warning)', 'partners'),
 ('penalty_window_days',     '90', 'Warning window (days)', 'partners'),
 ('platform_charge_paise',   '3000', 'Partner platform charge per day from Gold', 'partners'),
 ('tomorrow_toggle',         '{"from":12,"to":24}', 'Tomorrow ON/OFF can be changed between (hours)', 'partners'),
 ('explain_hours',           '24', 'Hours a partner has to explain a notice', 'partners'),
 ('autopay_notice_days',     '2', 'Autopay notice before renewal (days)', 'customers')
ON CONFLICT (key) DO NOTHING;
UPDATE settings SET value = '10000', label = 'Platform fee per plan (GST included)' WHERE key = 'plan_fee_paise';
UPDATE settings SET value = '[{"code":"gold","name":"Gold","from":5101,"reward_paise":500000},{"code":"platinum","name":"Platinum","from":20001,"reward_paise":1000000},{"code":"jallink","name":"JalLink Partner","from":40001,"reward_paise":0,"benefit":"Family Mediclaim or child''s school fees (up to ₹12,000/yr)"}]' WHERE key = 'stages';
UPDATE settings SET value = '{"days":15,"within":90,"min_bottles":1,"tempo_only":true}' WHERE key = 'referral_rule';

-- ------------------------------------------------------------ customers: referral code, free bottles, autopay
ALTER TABLE customers
  ADD COLUMN IF NOT EXISTS ref_code TEXT,
  ADD COLUMN IF NOT EXISTS referred_by UUID REFERENCES users(id),
  ADD COLUMN IF NOT EXISTS referred_at TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS autopay_on BOOLEAN NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS autopay_free BOOLEAN NOT NULL DEFAULT true,
  ADD COLUMN IF NOT EXISTS biz_intro_seen BOOLEAN NOT NULL DEFAULT false;
CREATE UNIQUE INDEX IF NOT EXISTS customers_ref_code ON customers(ref_code) WHERE ref_code IS NOT NULL;
ALTER TABLE users ADD COLUMN IF NOT EXISTS lang TEXT;

CREATE TABLE IF NOT EXISTS free_bottles (                       -- free-bottle ledger, + earned, − used
  id          BIGSERIAL PRIMARY KEY,
  customer_id UUID NOT NULL REFERENCES users(id),
  delta       INT NOT NULL,
  kind        TEXT NOT NULL CHECK (kind IN ('referral','renewal','bulk','expired','adjust')),
  friend_id   UUID REFERENCES users(id),
  plan_id     UUID REFERENCES plans(id),                         -- the friend's renewal, or the plan that used them
  bulk_id     UUID REFERENCES bulk_orders(id),
  note        TEXT,
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS free_bottles_customer ON free_bottles(customer_id, created_at DESC);
CREATE UNIQUE INDEX IF NOT EXISTS free_bottles_one_per_renewal ON free_bottles(plan_id) WHERE kind = 'referral';

ALTER TABLE payments ADD COLUMN IF NOT EXISTS free_used INT NOT NULL DEFAULT 0;
ALTER TABLE plans ADD COLUMN IF NOT EXISTS free_used INT NOT NULL DEFAULT 0;

-- ------------------------------------------------------------ partner availability and location
CREATE TABLE IF NOT EXISTS partner_days (                       -- OFF days (no row = ON)
  partner_id UUID NOT NULL REFERENCES partners(id),
  date       DATE NOT NULL,
  how        TEXT NOT NULL CHECK (how IN ('advance','same_day','suspended')),
  set_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (partner_id, date)
);
ALTER TABLE partners
  ADD COLUMN IF NOT EXISTS vehicle TEXT CHECK (vehicle IN ('tempo','two_wheeler','other')),
  ADD COLUMN IF NOT EXISTS photo TEXT,
  ADD COLUMN IF NOT EXISTS last_lat DOUBLE PRECISION,
  ADD COLUMN IF NOT EXISTS last_lng DOUBLE PRECISION,
  ADD COLUMN IF NOT EXISTS last_at TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS suspended_until DATE;

-- ------------------------------------------------------------ live bulk orders and delivery codes
ALTER TABLE bulk_orders DROP CONSTRAINT IF EXISTS bulk_orders_status_check;
ALTER TABLE bulk_orders ADD CONSTRAINT bulk_orders_status_check
  CHECK (status IN ('requested','broadcast','accepted','declined','expired','delivered','cancelled'));
ALTER TABLE bulk_orders
  ALTER COLUMN area_id DROP NOT NULL,
  ALTER COLUMN partner_id DROP NOT NULL,
  ADD COLUMN IF NOT EXISTS live BOOLEAN NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS lat DOUBLE PRECISION,
  ADD COLUMN IF NOT EXISTS lng DOUBLE PRECISION,
  ADD COLUMN IF NOT EXISTS address TEXT,
  ADD COLUMN IF NOT EXISTS own_until TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS accepted_at TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS code TEXT,
  ADD COLUMN IF NOT EXISTS free_used INT NOT NULL DEFAULT 0;
CREATE TABLE IF NOT EXISTS bulk_offers (                        -- who a live order was offered to
  bulk_id    UUID NOT NULL REFERENCES bulk_orders(id),
  partner_id UUID NOT NULL REFERENCES partners(id),
  price      INT NOT NULL,
  status     TEXT NOT NULL DEFAULT 'open' CHECK (status IN ('open','accepted','declined','gone')),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (bulk_id, partner_id)
);
ALTER TABLE deliveries ADD COLUMN IF NOT EXISTS code TEXT;
ALTER TABLE deliveries ADD COLUMN IF NOT EXISTS away_m INT;          -- distance from the pin when marked

-- ------------------------------------------------------------ partner money: charges, penalties, rewards
ALTER TABLE wallet_ledger DROP CONSTRAINT IF EXISTS wallet_ledger_kind_check;
ALTER TABLE wallet_ledger ADD CONSTRAINT wallet_ledger_kind_check
  CHECK (kind IN ('delivery','stage_bonus','referral_bonus','withdrawal','withdrawal_return','adjust','platform_charge','penalty'));
CREATE UNIQUE INDEX IF NOT EXISTS wallet_ledger_one_charge_a_day ON wallet_ledger(partner_id, ref) WHERE kind = 'platform_charge';
ALTER TABLE stage_events DROP CONSTRAINT IF EXISTS stage_events_status_check;
ALTER TABLE stage_events ADD CONSTRAINT stage_events_status_check CHECK (status IN ('to_approve','to_pay','paid','to_arrange','arranged'));
ALTER TABLE stage_events ADD COLUMN IF NOT EXISTS choice TEXT;       -- mediclaim | school
ALTER TABLE partner_referrals DROP CONSTRAINT IF EXISTS partner_referrals_status_check;
ALTER TABLE partner_referrals ADD CONSTRAINT partner_referrals_status_check CHECK (status IN ('tracking','qualified','paid','failed','not_tempo'));

CREATE TABLE IF NOT EXISTS notices (                            -- complaints and incidents against a partner
  id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  partner_id  UUID NOT NULL REFERENCES partners(id),
  delivery_id UUID REFERENCES deliveries(id),
  customer_id UUID REFERENCES users(id),
  kind        TEXT NOT NULL CHECK (kind IN ('not_received','gps_away','no_delivery','complaint')),
  details     TEXT,
  explanation TEXT,
  explained_at TIMESTAMPTZ,
  explain_by  TIMESTAMPTZ NOT NULL,
  status      TEXT NOT NULL DEFAULT 'open' CHECK (status IN ('open','warning','penalty','dismissed')),
  amount      INT NOT NULL DEFAULT 0,
  decided_at  TIMESTAMPTZ,
  decided_by  UUID,
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS notices_partner ON notices(partner_id, created_at DESC);

-- ------------------------------------------------------------ partner documents (7, all required)
CREATE TABLE IF NOT EXISTS partner_documents (
  partner_id UUID NOT NULL REFERENCES partners(id),
  kind       TEXT NOT NULL CHECK (kind IN ('vehicle','rc','licence','aadhaar','pan','gst','light_bill')),
  number_enc TEXT,
  number_last4 TEXT,
  file       TEXT,                                               -- stored file name
  status     TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending','verified','rejected')),
  reason     TEXT,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  checked_at TIMESTAMPTZ,
  PRIMARY KEY (partner_id, kind)
);
CREATE TABLE IF NOT EXISTS bank_changes (                       -- bank change waits for admin approval
  id         UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  partner_id UUID NOT NULL REFERENCES partners(id),
  holder     TEXT NOT NULL,
  account_enc TEXT NOT NULL,
  last4      TEXT NOT NULL,
  ifsc       TEXT NOT NULL,
  pan_enc    TEXT,
  status     TEXT NOT NULL DEFAULT 'requested' CHECK (status IN ('requested','approved','rejected')),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  decided_at TIMESTAMPTZ
);

-- ------------------------------------------------------------ help tickets with replies
ALTER TABLE support_requests ADD COLUMN IF NOT EXISTS category TEXT;
ALTER TABLE support_requests ADD COLUMN IF NOT EXISTS code TEXT;
CREATE SEQUENCE IF NOT EXISTS ticket_seq START 1001;
CREATE TABLE IF NOT EXISTS support_replies (
  id         BIGSERIAL PRIMARY KEY,
  request_id UUID NOT NULL REFERENCES support_requests(id),
  from_admin BOOLEAN NOT NULL,
  body       TEXT NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- ------------------------------------------------------------ Business Contact directory
CREATE TABLE IF NOT EXISTS biz_categories (
  code  TEXT PRIMARY KEY,
  name  TEXT NOT NULL,
  icon  TEXT NOT NULL DEFAULT 'store',
  color TEXT NOT NULL DEFAULT '#0449A0',
  sort  INT NOT NULL DEFAULT 0,
  active BOOLEAN NOT NULL DEFAULT true
);
INSERT INTO biz_categories(code, name, icon, color, sort) VALUES
 ('salon', 'Salon & Beauty', 'salon', '#B0306A', 1),
 ('food', 'Food & Restaurant', 'food', '#C25A12', 2),
 ('grocery', 'Grocery & Daily Needs', 'grocery', '#1F7A2E', 3),
 ('medical', 'Medical & Health', 'medical', '#1565C0', 4),
 ('home', 'Home Services', 'home', '#5E35B1', 5),
 ('auto', 'Auto & Transport', 'auto', '#B71C1C', 6),
 ('education', 'Education & Training', 'education', '#00796B', 7),
 ('other', 'Other', 'store', '#455A64', 8)
ON CONFLICT (code) DO NOTHING;
CREATE TABLE IF NOT EXISTS biz_listings (
  id         UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  owner_id   UUID NOT NULL REFERENCES users(id),
  name       TEXT NOT NULL,
  category   TEXT NOT NULL REFERENCES biz_categories(code),
  city       TEXT NOT NULL,
  area       TEXT NOT NULL,
  address    TEXT NOT NULL,
  lat        DOUBLE PRECISION NOT NULL,
  lng        DOUBLE PRECISION NOT NULL,
  phone      TEXT NOT NULL,
  whatsapp   TEXT,
  hours      JSONB NOT NULL DEFAULT '{}',                         -- {"1":["10:00","20:00"],...,"7":null}
  closed_until DATE,
  photo      TEXT,
  status     TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending','approved','rejected','suspended','removed')),
  reason     TEXT,
  consent_at TIMESTAMPTZ NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  decided_at TIMESTAMPTZ,
  removed_at TIMESTAMPTZ
);
CREATE INDEX IF NOT EXISTS biz_listings_live ON biz_listings(status, category);
CREATE TABLE IF NOT EXISTS biz_ratings (
  listing_id UUID NOT NULL REFERENCES biz_listings(id),
  user_id    UUID NOT NULL REFERENCES users(id),
  stars      SMALLINT NOT NULL CHECK (stars BETWEEN 1 AND 5),
  hidden     BOOLEAN NOT NULL DEFAULT false,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (listing_id, user_id)
);
CREATE TABLE IF NOT EXISTS biz_reports (
  id         UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  listing_id UUID NOT NULL REFERENCES biz_listings(id),
  user_id    UUID NOT NULL REFERENCES users(id),
  reason     TEXT NOT NULL CHECK (reason IN ('wrong_number','closed')),
  note       TEXT,
  status     TEXT NOT NULL DEFAULT 'open' CHECK (status IN ('open','resolved')),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- ------------------------------------------------------------ banners: Home ads and Business info banners
CREATE TABLE IF NOT EXISTS banners (
  id         UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  place      TEXT NOT NULL CHECK (place IN ('home_ad','biz_info')),
  title      TEXT NOT NULL,
  subtitle   TEXT,
  image      TEXT,                                                -- stored file name or https URL
  link       TEXT,                                                -- https URL opened on tap
  sort       INT NOT NULL DEFAULT 0,
  active     BOOLEAN NOT NULL DEFAULT true,
  starts_on  DATE,
  ends_on    DATE,
  clicks     INT NOT NULL DEFAULT 0,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
INSERT INTO settings(key, value, label, grp) VALUES
 ('biz_intro_video', '""', 'Business Contact intro video (https URL)', 'directory'),
 ('biz_radius_km',   '10', 'Business Contact nearby radius (km)', 'directory')
ON CONFLICT (key) DO NOTHING;
UPDATE settings SET value = 'true' WHERE key = 'switch_directory';

-- ------------------------------------------------------------ uploaded photos (documents, business photos, banners)
-- Kept in the database: no extra folders on the server, and they are in every backup.
CREATE TABLE IF NOT EXISTS files (
  id         UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  owner_id   UUID REFERENCES users(id),
  purpose    TEXT NOT NULL CHECK (purpose IN ('document','business','banner','partner_photo')),
  mime       TEXT NOT NULL CHECK (mime IN ('image/jpeg','image/png','image/webp','application/pdf','video/mp4')),
  size       INT NOT NULL,
  data       BYTEA NOT NULL,
  public     BOOLEAN NOT NULL DEFAULT false,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
