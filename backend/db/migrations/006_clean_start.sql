-- =====================================================================
-- 006  CLEAN START for real end-to-end testing.
-- Removes every demo customer, partner, order, payment and history row.
-- Keeps app configuration: settings, plan catalog, default rider pay rates,
-- business categories, partner tiers, discount rules, admin roles, zones.
-- Adds partner_invites (fleet owner adds a rider by phone number).
-- =====================================================================
CREATE TEMP TABLE keep_pay_rates ON COMMIT DROP AS
  SELECT tier, amount_per_can, effective_from, effective_to FROM partner_pay_rates WHERE partner_id IS NULL;

TRUNCATE
  users, user_roles, devices, otp_requests, sessions, addresses,
  business_profiles, business_photos, business_ratings, business_reports,
  partners, vehicles, routes, partner_members, duty_sessions, documents, delivery_slots, bank_accounts,
  partner_rates, partner_pay_rates, orders, payments, refunds, invoices,
  subscriptions, schedules, subscription_pauses, deliveries, delivery_events, delivery_reassignments,
  tickets, ticket_messages, partner_ratings, referral_accounts, referral_invites, referral_uses,
  credit_ledger, partner_ledger, payouts, partner_referrals, partner_daily_stats, partner_tier_history,
  notifications, notification_prefs,
  partner_service_areas, partner_connections, area_waitlist, location_pings
CASCADE;

INSERT INTO partner_pay_rates(tier, amount_per_can, effective_from, effective_to)
  SELECT tier, amount_per_can, effective_from, effective_to FROM keep_pay_rates;

CREATE TABLE IF NOT EXISTS partner_invites (
  id           UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  partner_id   UUID NOT NULL REFERENCES partners(id) ON DELETE CASCADE,
  phone        TEXT NOT NULL CHECK (phone ~ '^\+91[6-9][0-9]{9}$'),
  name         TEXT NOT NULL,
  vehicle_model TEXT,
  vehicle_no   TEXT,
  invited_by   UUID REFERENCES users(id),
  created_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
  accepted_at  TIMESTAMPTZ,
  cancelled_at TIMESTAMPTZ
);
CREATE UNIQUE INDEX IF NOT EXISTS partner_invites_open ON partner_invites(phone) WHERE accepted_at IS NULL AND cancelled_at IS NULL;

CREATE SEQUENCE IF NOT EXISTS partner_code_seq START 1001;
CREATE SEQUENCE IF NOT EXISTS member_code_seq START 2001;
