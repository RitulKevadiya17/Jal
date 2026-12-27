# JalLink go-live checklist

Everything JalLink needs to go from test mode to real customers, in order. Each service works in
test mode until its keys are added, so you can do these one at a time.

Secrets (passwords, keys, connection strings) are typed only by you: into the server's
`/etc/jallink/env` file or the provider's own website. Never paste them into chat, GitHub or the app.

| # | What | Who | Time |
|---|------|-----|------|
| 1 | Business details (registration, GST if any, current account) | You | depends |
| 2 | Domain | You | 1 day |
| 3 | Server, Cloudflare, backup storage | You buy, we set up together | 1–2 hours |
| 4 | Business details in the admin website | You | 10 min |
| 5 | SMS: DLT registration + MSG91 | You | 1–3 weeks (start early) |
| 6 | Phone notifications: Firebase | You + me | 30 min |
| 7 | Payments: Razorpay + RazorpayX | You (KYC) + me | 3–14 days |
| 8 | Google Play | You + me | 2–3 weeks incl. testing |
| 9 | Closed test with real partners and customers | Everyone | 1–2 weeks |
| 10 | Launch day | Everyone | 1 day |

---

## 1. Business details
Razorpay, DLT registration and RazorpayX all ask for them:
- Business registration (proprietorship, partnership, LLP or company) and PAN.
- GSTIN, if you are registered (or will be).
- A current bank account in the business name (for Razorpay settlements and RazorpayX).
- A business address, support email and phone number.

## 2. Domain
Buy one (for example `jallink.in`) from any registrar. After step 3, add an **A record** for the
domain and for `www` pointing to the server's public IP address.

## 3. Server and database
Chosen: one **Hostinger VPS KVM 2** in **India (Mumbai)** (Ubuntu 24.04, 2 vCPU, 8 GB) with the database on it,
**Cloudflare** (free) in front for DNS and protection, an hourly **encrypted backup copy in Cloudflare R2**
(away from the server), and phone alerts through the ntfy app. Accounts to run it: Hostinger (domain and server),
Cloudflare, UptimeRobot. About ₹800–1,200 a month (24-month term) plus GST. Step-by-step: `deploy/README.md`.

Result: `https://<your domain>` (website), `https://<your domain>/admin` (admin), and the app
talks to `https://<your domain>`.

Later, when the business grows: move the database to a managed PostgreSQL in Mumbai (with automatic failover). It's one planned switch-over at night.

## 4. Business details in the admin website
Admin → Settings → **Business details**: business name as registered, address, GSTIN, support
email, grievance officer name and email. These appear on the public pages (Privacy, Terms,
Refunds, Contact) straight away. Also set **Support phone** and **Support WhatsApp** (General).

Read the pages at `/terms`, `/refunds`, `/privacy`, `/partner-rules` and have a lawyer or CA look
at them before launch.

## 5. SMS (login codes and delivery messages)
India requires every business SMS to be registered on DLT.
1. Register your business as a **Principal Entity** on a DLT portal (Jio, Vi, Airtel or BSNL).
2. Register a **sender ID (header)**, e.g. `JALLNK`.
3. Register two **templates**:
   - Login code (category: Service Implicit / OTP), e.g.
     `{#var#} is your JalLink login code. It expires in 10 minutes. Do not share it.`
   - Delivery (Service Implicit), e.g.
     `JalLink: {#var#} bottle(s) delivered by {#var#} at {#var#}. Not received? Report in the app within 3 hours.`
4. Create a **MSG91** account, link the DLT entity, header and templates, and create the matching
   MSG91 OTP template and flow.
5. On the server, fill in `MSG91_AUTH_KEY`, `MSG91_OTP_TEMPLATE`, `MSG91_DELIVERY_TEMPLATE`, then
   `sudo systemctl restart jallink`.
6. Admin → Settings → Switches: turn on **switch_sms** when delivery SMS should start.

Until this is done, the login code is `1234` (test mode) and delivery messages arrive as in-app
notifications. **Do not launch publicly with test-mode login.**

## 6. Phone notifications (Firebase)
1. In the Firebase console, create a project (free plan is enough). Turn off Google Analytics if
   you don't need it.
2. Add an **Android app** with package name `in.jallink.jallink`; download `google-services.json`.
   Put it in `mobile/android/app/` (it is not secret but keep it out of public repos if you prefer).
3. Project settings → Service accounts → **Generate new private key**. On the server, put the
   whole JSON on one line as `FCM_SERVICE_ACCOUNT=...` in `/etc/jallink/env`, then restart.
   This file *is* secret.
4. Tell me when 2 is done: I add `firebase_core` / `firebase_messaging` to the app and fill in
   `lib/data/push.dart` (`registerPush`). The server already sends pushes.

## 7. Payments (Razorpay) and partner payouts (RazorpayX)
**Razorpay** (customers pay):
1. Sign up at razorpay.com and complete KYC with the business details. Razorpay checks your website,
   so the policy pages (step 4) must be live first.
2. Ask Razorpay to allow **manual capture** (authorise now, capture later). JalLink holds the
   money when a customer asks for a plan and captures it only when the partner accepts.
   Set the auto-refund window for uncaptured payments to at least 1 day.
3. Create **live API keys**. On the server: `RAZORPAY_KEY_ID`, `RAZORPAY_KEY_SECRET`; restart.
4. Tell me when 3 is done: I add `razorpay_flutter` to the app and fill in `lib/data/payments.dart`.
   Test with Razorpay **test keys** first (on a test server), then switch to live keys.

**RazorpayX** (paying partners, optional at first):
1. Open a RazorpayX account (needs the business current account).
2. Create API keys and note the account number. On the server: `RAZORPAYX_KEY_ID`,
   `RAZORPAYX_KEY_SECRET`, `RAZORPAYX_ACCOUNT`; restart.

Until RazorpayX is set up, withdrawals are **manual**: Admin → Money shows the partner's bank
details; you pay from your bank and enter the UTR.

### Map tiles
The app's maps use OpenStreetMap's free tiles, which are for testing only (their rules forbid heavy app use).
Before the closed test, sign up for a tile service with a free tier, for example **MapTiler** (maptiler.com),
**Stadia Maps** or **Thunderforest**, and restrict the key to the app where the service allows it. Then in
Admin → Settings → App map, paste its tile address (it must start with `https://` and contain `{z}`, `{x}`
and `{y}`) and its credit line. Phones pick it up the next time the app opens; no new app needed.

## 8. Google Play
1. Create a **Google Play developer account** (one-time US$25 fee and identity check). An
   **organisation** account (needs a D-U-N-S number) avoids the new-personal-account rule of
   running a closed test with at least 12 testers for 14 days before going public.
2. App signing: I create the upload key with you; you keep the key file and its password safe
   (never in GitHub). Play App Signing holds the real signing key.
3. Store listing: name, short and full description, icon, feature graphic, phone screenshots.
4. **Policy forms** (answers that match how JalLink works):
   - Privacy policy URL: `https://<domain>/privacy`
   - Account deletion URL: `https://<domain>/delete-account` (in-app: Account → Delete my account)
   - Data safety: collects phone number, name, email (optional), approximate and precise location
     (address map pin; partners' location only when tapping Delivered), purchase history,
     financial info (partners' bank details, encrypted), app interactions for support.
     Data is encrypted in transit; users can request deletion; no data sold; not used for ads.
   - Location permission: foreground only, used for setting the home address and proof of
     delivery. No background location.
   - Financial features: the app takes payments for a physical service (water delivery), so it uses
     Razorpay, not Google Play billing.
   - Target audience: 18+. Content rating questionnaire. Ads: none.
5. Upload an Android App Bundle (`flutter build appbundle`) to **Internal testing** for quick checks.
6. With a personal account: move it to **Closed testing** and keep at least **12 testers opted in for 14 days in a row**; only then can you apply for production. Internal and open testing don’t count towards this. Don’t keep uploading new builds during those 14 days unless something is broken.

## 9. Closed test
- Your phone, 2–3 real partners in Surat and 12+ customers (family, friends, their customers), on the Play **Closed testing** track so it also meets Google’s 14-day rule.
- Real small payments with live keys. Check: request → accept → delivery SMS → report → wallet →
  withdrawal → bank.
- Watch Admin → Today every day; fix anything confusing.

## 10. Launch day
- Set `ALLOW_TEST_CLOCK=0` in `/etc/jallink/env`, then remove all test data: `sudo jallink-launch-cleanup`.
  It takes a backup, lists what it will remove, and only goes ahead when you type `WIPE TEST DATA`.
  It keeps settings, admin logins, JalLink managers and the audit log (add `--managers` if the managers were only for testing).
- Check `/health`, a backup has run (`ls /var/backups/jallink`), and the restore test log.
- Move the Play release from closed testing to production.
