# JalLink

20 litre water-jar delivery in Gujarat, starting in Surat. One Android app for customers, delivery
partners and their team members; one server for the app, the admin website and the public website.

| Folder | What it is |
|---|---|
| `mobile/` | The Flutter app (Android). English and Gujarati. |
| `backend/api/` | The server: Node 20 with no npm packages, PostgreSQL 16. Runs its own database migrations on start. |
| `backend/db/migrations/` | The database, step by step (`001`…`004`). |
| `backend/admin/` | Admin website, served at `/admin`. |
| `backend/site/` | Public website files (home, terms, refunds, privacy, partner rules, contact, delete account, test app download). |
| `deploy/` | Server setup and day-to-day scripts. Start with `deploy/README.md`. |
| `docs/GO-LIVE.md` | Everything needed to go live: accounts, SMS, payments, Play Store, launch day. |
| `docs/store/` | Play Store icon (512 px) and its source. |

## On this laptop (VS Code → Terminal → Run Task)

| Task | Use it to |
|---|---|
| 5. check code (analyze) | Check the app code. Should say “No issues found!”. |
| 6. run tests | Run the app's unit tests. |
| 12. run ONLINE on phone | Build and install on the USB phone, talking to the server in `mobile/api_url.txt`. |
| 13. build ONLINE APK to share | Make an APK for testers (put it on the website with `jallink-publish-apk`). |
| 15–17. LOCAL | Run a database and the server on this laptop, and the app on the USB phone against it. |
| 14. publish to GitHub | Commit and push, with the message in `commit-message.txt`. |

Server tests (on any machine with Node 20 and PostgreSQL): `cd backend/api && npm test`
(needs `DATABASE_URL` pointing at an empty test database).
