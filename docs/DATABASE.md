# JalLink database design

PostgreSQL 16. One database serves the customer app, the delivery partner app and the admin web.
Schema: `backend/db/migrations/001_init.sql` · default rules: `002_seed_rules.sql` ·
test of the referral worked example: `backend/db/tests/referral_worked_example.sql` (passes).

## Principles

1. **The admin controls every rule.** Discount %, referral %, slot counts, cut-off time, issue window,
   pause limit, partner pay per can, tier targets and rewards, withdrawal limits, categories, plans,
   promo codes. They live in tables (`settings`, `discount_rules`, `partner_tiers`, `plan_catalog`,
   `partner_rates`, `partner_pay_rates`, `business_categories`). No app hard-codes a number.
2. **Every rule change is recorded.** `settings` copies each change to `settings_history` automatically
   (database trigger). Every other admin/system write goes to `audit_log` with before/after and reason.
3. **Money is in paise** (`BIGINT`): ₹749 = `74900`. No floating point.
4. **Money is never edited, only appended.** Customer credit → `credit_ledger`. Partner wallet →
   `partner_ledger`. Balances are views (`v_credit_balance`, `v_partner_wallet`). A correction is a new row.
5. **The bill is frozen on the order.** `orders` stores subtotal, mode, discount, referrer, promo,
   credit used and total, and a database check enforces `total = subtotal − discounts − credit`.
6. **Rules are also checked in the database** where it's cheap: you can't take the instant discount
   and support a referrer on the same order; you can't refer yourself; one live plan per address;
   one earning per delivery; a give slot can only be held by one invite.

## Map of tables (55)

| Area | Tables | Admin web can… |
|---|---|---|
| Rules | `settings`, `settings_history`, `discount_rules`, `partner_tiers` | edit every rule, create promo codes, set tier targets/rewards, see change history |
| Admin & audit | `admin_users`, `admin_roles`, `audit_log` | manage staff and permissions, trace any change |
| Users & login | `users`, `user_roles`, `devices`, `otp_requests`, `sessions` | search users, block a number/device, see login attempts |
| Customer data | `addresses`, `notification_prefs`, `notifications`, `broadcasts` | correct addresses, send broadcasts |
| Business directory | `business_categories`, `business_profiles`, `business_photos`, `business_ratings`, `business_reports` | manage categories, moderate listings and reports |
| Partners | `zones`, `partners`, `partner_members`, `routes`, `vehicles`, `documents`, `delivery_slots`, `duty_sessions`, `bank_accounts` | approve partners and documents, draw zones, assign managers, see the whole fleet |
| Plans & prices | `plan_catalog`, `partner_rates`, `partner_pay_rates` | add/retire plans, approve partner rates, set pay per can |
| Buying | `orders`, `payments`, `refunds`, `invoices` | see every bill, refund, re-send invoices |
| Plans in use | `subscriptions`, `schedules`, `subscription_pauses` | pause/extend/cancel any plan with a reason |
| Deliveries | `deliveries`, `delivery_events`, `delivery_reassignments`, `partner_ratings` | live board, full timeline per delivery, proof (QR/code/photo + GPS) |
| Issues | `tickets`, `ticket_messages` | support queue, resolve, refund |
| Customer referrals | `referral_accounts`, `referral_invites`, `referral_uses`, `credit_ledger` | raise one user's slots, reverse a referral, adjust credit |
| Partner money | `partner_ledger`, `payouts`, `partner_referrals`, `partner_daily_stats`, `partner_tier_history` | approve payouts, holds/deductions, run tier rewards |

## How the main flows use the tables

**Customer buys a plan**
`orders` (bill frozen) → `payments` (Razorpay; captured only after signature + webhook) →
`subscriptions` (jars_total, starts/ends) → `schedules` (days, slot) → nightly job at
`daily_cutoff_time` creates tomorrow's `deliveries`.

**Referral at checkout (support mode)**
Order has `save_mode='referral'`, `referrer_user_id`, zero instant discount →
on capture: `referral_uses` row (consumes 1 GIVE of referrer, 1 TAKE of buyer; slot counts come from
`v_referral_slots`) → `credit_ledger` +5% for the referrer in state `pending` → becomes `available`
after the buyer's first completed delivery (`credit_release_rule`). Invites (`referral_invites`) must be
accepted before they can be used; an invite holds a give slot until it is accepted, declined or expires.

**Delivery and the shared 3-hour clock**
Rider scans the QR (`qr_nonce`) or enters the code (`handover_code_hash`) → `deliveries.status='delivered'`,
`issue_window_ends_at = now + issue_window_hours`, `subscriptions.jars_used + n` →
`partner_ledger` earning in state `processing`, `available_at = issue_window_ends_at`.
A job releases it to `available`. A `tickets` row puts it in `held`; a refund adds a `deduction`.

**Team today (fleet owner)** reads `v_team_today` (per rider: assigned, delivered, route, vehicle).
BEHIND uses `behind_threshold_pct`.

**Partner tiers** — monthly job sums `partner_daily_stats.cans_done`, picks the highest `partner_tiers`
row met (including `consecutive_months`), writes `partner_tier_history` and a `tier_reward` ledger row.

## What the admin web will show (reads)

- Customer 360: profile, addresses, plans, deliveries, payments, credit ledger, slots, invites, tickets, business listing.
- Partner 360: team, routes, vehicles, documents, zone, rates, deliveries, wallet ledger, payouts, tier, referrals.
- Money: orders/payments/refunds reconciliation, credit liability (sum of available credit), payout queue.
- Rules: every row of `settings`, promo codes, tiers, plans, pay rates, with history.

## Later, if needed
PostGIS for zone polygons (now GeoJSON in JSONB, checked in the API) · table partitioning for
`deliveries`/`delivery_events` past ~50M rows · read replica for admin reports.
