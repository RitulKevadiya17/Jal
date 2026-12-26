# Setting up the JalLink server

One script turns a fresh **Ubuntu 24.04** server into a running JalLink:
- the JalLink program and database;
- https for your domain;
- firewall, protection against password guessing, automatic security updates;
- a speed limit per visitor (20 login tries a minute, 300 requests a minute) and phone alerts for errors;
- hourly backups, with an encrypted copy outside AWS;
- a weekly test that the backups really restore.

Chosen setup: **AWS Lightsail, Mumbai, 2 GB, database on the same server** (about ₹1,700 a month with GST).

Never paste passwords, keys or connection strings into chat or GitHub. You type them only into the provider's website or into the script when it asks.

---

## Part 1: Buy and prepare (you)

### 1. Domain
Buy e.g. `jallink.in` for 2–3 years, in the business name. Turn on auto-renew, transfer lock and 2-step login.

### 2. Cloudflare (free)
1. Create an account at cloudflare.com with 2-step login. Choose **Add a domain**, then the **Free** plan.
2. Cloudflare shows two **nameservers**. At your domain registrar, replace the nameservers with these two. It can take a few hours to take effect.

### 3. AWS Lightsail server
1. Create an AWS account. Turn on **MFA** (2-step login) for the main (root) login.
2. In **Billing**, create a budget alert, for example at $40 a month.
3. Lightsail → **Create instance**:
   - Region **Mumbai (ap-south-1)**
   - **Linux/Unix → OS only → Ubuntu 24.04 LTS**
   - Plan **2 GB RAM** ($12)
   - Name `jallink-1`
   - Turn on **Automatic snapshots**, at 3 AM
4. **Networking** tab → **Create static IP** and attach it to `jallink-1`. Note the IP address.
5. Still on **Networking**, in the IPv4 firewall, **add HTTPS (443)**. HTTP (80) and SSH (22) are there already. For SSH, tick **"Restrict to Lightsail browser SSH"**, so only you, from the AWS website, can log in.

### 4. Point the domain at the server
In Cloudflare → DNS, add:
- `A` record, name `@`, value = the static IP, **Proxy status: DNS only (grey cloud)** for now
- `A` record, name `www`, same IP, DNS only

Grey cloud is needed so the server can get its https certificate first. You switch to orange in Part 3.

### 5. Backup storage outside AWS (pick one)
- **Backblaze B2**: create an account with 2-step login. Create a **private** bucket, e.g. `jallink-backups-<random>`, with Object Lock **off**. Under **Lifecycle settings**, keep only the last 30 days. Then **Application Keys → Add a new key**, allowed for that bucket only, read and write. Note the *keyID* and *applicationKey*; the key is shown once.
- **Cloudflare R2**: R2 → create a bucket. Then **Manage R2 API tokens** → Object Read & Write for that bucket. Note the account ID, access key ID and secret.

### 6. Alerts (free, optional but recommended)
- **healthchecks.io**: create a check named "JalLink backups", period 1 hour, grace 2 hours. Copy its ping URL. If backups stop, it emails you.
- **Error alerts on your phone (ntfy)**: install the free **ntfy** app and subscribe to a topic with a long, hard-to-guess name, e.g. `jallink-alerts-7f3k9q2m`. In Part 2 you put `https://ntfy.sh/<that name>` after `ALERT_URL=`. The server then sends an alert if it hits an error, crashes, or loses the database (at most one every 10 minutes).
- **UptimeRobot**: done after Part 2, see Part 3.

---

## Part 2: Run the setup (together)

1. Lightsail → `jallink-1` → **Connect using SSH**. A terminal opens in your browser.
2. Get the code and run the setup. For the private repository, git asks for your GitHub username and a **personal access token** with read access to the repo, not your password.
   ```
   git clone https://github.com/RitulKevadiya17/Jal.git
   sudo bash Jal/deploy/setup.sh
   ```
3. Answer the questions:
   - domain, and email for certificate notices
   - repository (press Enter for the default), branch `main`
   - database `local` (press Enter)
   - your mobile number, which becomes the first admin
   - backups outside AWS: `b2` or `r2`, then the bucket and keys from Part 1 step 5. Keys are not shown on screen.
4. At the end the script prints **the backup key**. **Save it in your password manager now, and keep a printed copy somewhere safe.** Without it the backup copies outside AWS can't be opened.
5. Alerts: `sudo nano /etc/jallink/env`. Paste the healthchecks.io URL after `BACKUP_PING_URL=` and the ntfy URL after `ALERT_URL=`, then save with Ctrl+O, Enter, Ctrl+X, and run `sudo systemctl restart jallink`.
6. Open `https://<domain>/admin` and sign in with your mobile number. The code is `1234` until SMS is set up. Fill in **Settings → Business details**.

---

## Part 3: Turn on Cloudflare protection (5 minutes)

1. Cloudflare → **SSL/TLS** → mode **Full (strict)**.
2. **SSL/TLS → Edge Certificates**: leave **Always Use HTTPS off**. The server already sends visitors to https, and keeping this off lets the certificate renew by itself. Turn on **Automatic HTTPS Rewrites**.
3. **DNS**: switch both records to **Proxied (orange cloud)**.
4. Check that `https://<domain>` still opens.
5. In the server terminal run `sudo jallink-lock-to-cloudflare`. After this, only Cloudflare can reach the website ports, so nobody can go around it. Run it again every few months; it refreshes Cloudflare's address list.
6. **UptimeRobot**: new monitor of type **Keyword** on `https://<domain>/health`, keyword `ok`, every 5 minutes. Add your email and phone as alert contacts.
7. Optional: **Lightsail → jallink-1 → Metrics → add alarms** for CPU above 80% and for failed status checks.

---

## Every day

| Do this | Command |
|---|---|
| Install the newest code from GitHub (backs up first, goes back by itself if it fails) | `sudo jallink-update` |
| Restart after changing `/etc/jallink/env` | `sudo systemctl restart jallink` |
| See the app's log live | `sudo journalctl -u jallink -f` |
| Is it running? | `curl -s localhost:8080/health` |
| Back up now | `sudo jallink-backup` |
| Backups and restore tests | `ls -lh /var/backups/jallink` · `tail -20 /var/log/jallink-backup.log` |
| Put a new test app on `https://<your domain>/app` (copy the APK up with `scp` first) | `sudo jallink-publish-apk ~/app-release.apk 0.4.0` |
| Launch day only: remove all test data (backs up first, asks you to type `WIPE TEST DATA`) | `sudo jallink-launch-cleanup` |

**What's backed up and where**
- **Every hour:** the database is saved on the server (last 48 hours, plus one a day for 14 days). An encrypted copy goes to B2 or R2, which keeps 30 days.
- **Every night:** Lightsail snapshot of the whole server (last 7).
- **Every Sunday:** the newest local backup **and** the newest outside copy are restored into a temporary database to prove they work. The result is in the backup log.

## If something goes really wrong

**Server broken or deleted**
1. Lightsail → Snapshots → create a new instance from the latest snapshot.
2. Attach the static IP to it.
3. Restore the newest hourly backup over the snapshot's database:
```
sudo systemctl stop jallink
set -a; . /etc/jallink/env; set +a
pg_restore --clean --if-exists --no-owner -d "$DATABASE_URL" /var/backups/jallink/jallink-YYYYMMDD-HHMM.dump
sudo systemctl start jallink
```

**AWS account lost:** set up a new server with this guide, then restore from the outside copy:
```
rclone --config /etc/jallink/rclone.conf copy offsite:<bucket>/jallink/jallink-YYYYMMDD-HHMM.dump.gpg .
gpg --batch --passphrase-file /etc/jallink/backup.key -d -o restore.dump jallink-YYYYMMDD-HHMM.dump.gpg
```
Put the saved backup key in `/etc/jallink/backup.key` first. Then run `pg_restore` as above with `restore.dump`.

## What's where

| Path | What |
|---|---|
| `/opt/jallink` | The code (a git checkout) |
| `/etc/jallink/env` | Secrets and service keys (root and the app only) |
| `/etc/jallink/backup.key` | Backup encryption key (keep a copy outside the server!) |
| `/etc/jallink/rclone.conf` | Keys for the outside backup bucket |
| `/etc/systemd/system/jallink.service` | The service (restarts by itself, starts on boot) |
| `/etc/caddy/Caddyfile` | https, domain, Cloudflare settings |
| `/var/backups/jallink` | Hourly backups |
| `/etc/cron.d/jallink` | Backup every hour at :05, restore test Sundays 4 AM |
