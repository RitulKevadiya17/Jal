# JalLink implementation plan

## Project layout

```
JalLink/
├─ mobile/            Flutter app: customer + delivery partner (one app, role chosen at login)
│  └─ lib/
│     ├─ core/        theme, router, money/date formatting, shared widgets (jar gauge, cards, pills)
│     ├─ data/        models, repositories (mock now → API later), rule calculators
│     └─ features/
│        ├─ auth/      login, OTP, address setup
│        ├─ customer/  home, partners, plans, checkout, payment, schedule, skip/pause, delivery,
│        │             issue, benefits/referrals, my plan, account, profile, business directory
│        └─ partner/   today, order, confirm delivery, issue, team, move deliveries,
│                      benefits, wallet, withdraw, account
├─ backend/           NestJS API (next phase)
│  └─ db/             PostgreSQL schema, seed rules, tests  ← done
├─ admin/             React admin web (later phase)
├─ docs/              DATABASE.md, this plan
├─ docker-compose.yml Postgres + Redis for local development
└─ setup.ps1          one-time Windows setup
```

## Phases

| # | Phase | What's delivered | Status |
|---|---|---|---|
| 0 | Foundations | DB schema (55 tables, admin-controlled rules), plan, design system | **Done** |
| 1 | App UI on mock data | All customer + partner screens, real navigation, real calculations (bill, slots, jars), runs on a phone with no server | **Done — run it** |
| 2 | Backend core | NestJS: OTP login (MSG91), JWT + refresh, users/roles, addresses, partners, plans/rates, settings API, audit log | Next |
| 3 | Buying | Checkout API (server computes bill), Razorpay orders + webhook, subscriptions, invoices | |
| 4 | Deliveries | Schedule → nightly round builder at cut-off, skip/pause, QR/code proof, 3-hour window job, tickets | |
| 5 | Referrals & money | Invites, referral uses, credit ledger, partner ledger, release job, payouts (RazorpayX), partner referrals, tiers | |
| 6 | App ↔ API | Swap mock repositories for API repositories (one file per feature), offline cache, push notifications | |
| 7 | Admin web | React: dashboard, customer 360, partner 360, approvals, rules editor (discounts, referral %, slots, tiers, pay), tickets, payouts, broadcasts, audit log | |
| 8 | Hardening & release | Play Integrity, rate limits, security review, load test, Play data-safety form, closed testing → production | |

Each phase ends with something you can run and review.

## How the admin web will control rewards and discounts

All of these are rows the admin edits; the API reads them on every request (cached 60 s):

| Rule | Where | Example |
|---|---|---|
| Instant discount % | `settings.instant_discount_pct` | 5 → 7 for Diwali |
| Referral credit % | `settings.referral_credit_pct` | 5 |
| GIVE / TAKE slots for new users | `settings.referral_give_slots / referral_take_slots` | 3 / 10 |
| One user's slots | `referral_accounts.give_limit` | raise an ambassador to 10 |
| Credit + instant together? | `settings.credit_allowed_with_instant` | true |
| Promo codes | `discount_rules` | `FIRST50` flat ₹50, first order only |
| Partner pay per can | `partner_pay_rates` | ₹22 / ₹25, or per partner |
| Tiers & rewards | `partner_tiers` | Gold 5,100 cans → ₹1,500 |
| Partner referral bonus | `settings.partner_referral_*` | ₹1,000 after 15 days within 60 |
| Cut-off, issue window, pause limit | `settings` | 20:00, 3 h, 15 days |

Every change lands in `settings_history` / `audit_log` with who and why.

## App architecture (Phase 1, built)

- **Flutter + Riverpod + go_router.** One app; the login role decides which shell opens.
- **Repository pattern:** screens only talk to `AppRepository`. Today it is `MockRepository`
  (in-memory, realistic data that matches the Figma). In Phase 6 an `ApiRepository` implements the same
  interface; screens don't change.
- **Rules in one place:** `data/rules.dart` holds the rule values (mirrors `settings`) and
  `BillCalculator` (same formula as the database check). In production the server returns the bill;
  the app only displays it.
- **Smooth UI:** Material 3, one design system (colours, type, spacing) in `core/theme.dart`,
  page transitions, skeleton-free instant mock data, 48 dp touch targets, light and dark themes.

## Security checklist (applies from Phase 2)
OTP rate limits · short-lived JWT + rotating refresh in Android Keystore · Play Integrity on login/payment ·
server-side bill and role checks · Razorpay signature + webhook · idempotency keys · admin 2FA + RBAC ·
audit log · encrypted PII · obfuscated release builds · no secrets in the app.

## Play Store checklist
Target API 36 · organisation developer account · permissions only in context (no SMS/contacts/storage
permissions; photo picker; camera on demand) · foreground location service while On duty only ·
in-app + web account deletion · data-safety form · UGC report/moderation for business listings ·
reviewer test logins for both roles.
