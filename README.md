# JalLink

Drinking-water jar delivery: **customer app + delivery partner app** (one Flutter app),
backend API and admin web (next phases), one PostgreSQL database.

## What's here now

| Folder | What | State |
|---|---|---|
| `mobile/` | Flutter app, customer + partner, all screens, runs on sample data | Ready to run |
| `backend/db/` | Database schema (55 tables), default rules, referral test | Tested on PostgreSQL 16 |
| `docs/` | `DATABASE.md` (design), `IMPLEMENTATION_PLAN.md` (phases) | |
| `setup.ps1` | One-time Windows setup | |
| `docker-compose.yml` | Local Postgres + Redis for the backend phase | |

## Run the app (first time)

1. Open PowerShell in this folder and run:
   ```
   powershell -ExecutionPolicy Bypass -File .\setup.ps1
   ```
   It installs Flutter if needed (to `C:\src\flutter`), generates the Android/iOS project files,
   installs packages, and runs the checks and tests.
2. Connect an Android phone with **USB debugging** on (or start an emulator from Android Studio).
3. Run:
   ```
   cd mobile
   flutter run
   ```

## Trying it

- **Customer:** Login → "I need water" → any 10-digit number starting 6–9 → any 6 digits →
  address → Home. Or on the code screen tap **Demo: returning customer** to jump to an active plan.
- **Delivery partner:** Login → "I deliver water" → number → code → Today.
  Use the **Demo: fleet owner / rider** switch on Today to see both views.
- Everything is clickable: checkout recalculates with the instant discount / support-a-referrer choice,
  skipping days updates the calendar, marking a delivery moves money to Processing, and so on.

## Rules the admin will control
All money rules (discount %, referral %, slots, partner pay, tiers, withdrawal limits…) live in the
`settings` and related tables. In the app they are mirrored in `mobile/lib/data/rules.dart` until the
API exists. See `docs/IMPLEMENTATION_PLAN.md`.

## Next phase
Backend API (NestJS) on this database, then swap the app's sample data for the API.
