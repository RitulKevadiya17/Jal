# Setting up the JalLink server

One script turns a fresh **Ubuntu 24.04** server into a running JalLink:
- the JalLink program and database;
- https for your domain;
- firewall, protection against password guessing, automatic security updates;
- a speed limit per visitor (20 login tries a minute, 300 requests a minute) and phone alerts for errors;
- hourly backups, with an encrypted copy outside the server's provider (Cloudflare R2);
- a weekly test that the backups really restore.

Chosen setup: **Hostinger VPS KVM 2 (2 vCPU, 8 GB, 100 GB NVMe), India (Mumbai), database on the same server**, Cloudflare in front. Accounts: Hostinger (domain + server), Cloudflare, UptimeRobot.

Never paste passwords, keys or connection strings into chat or GitHub. You type them only into the provider's website or into the script when it asks.

---

## Part 1: Buy and prepare (you)

### 1. Domain
Buy e.g. `jallink.in` for 2–3 years, in the business name. Turn on auto-renew, transfer lock and 2-step login.

### 2. Cloudflare (free)
1. Create an account at cloudflare.com with 2-step login. Choose **Add a domain**, then the **Free** plan.
2. Cloudflare shows two **nameservers**. At your domain registrar, replace the nameservers with these two. It can take a few hours to take effect.

### 3. Hostinger VPS
1. hostinger.com/in → **VPS** → **KVM 2** → choose **24 months** (locks the first price; renewal is higher).
2. In the cart, add nothing else. Daily backups are not needed: the server makes its own hourly backups.
3. Pay, then **Set up** the VPS:
   - Location **India (Mumbai)**. It can't be moved later without wiping the server.
   - Operating system: **Plain OS → Ubuntu 24.04**. No control panel, no apps.
   - Root password: a long new one, saved in your password manager. Never paste it in chat.
   - Malware scanner: on is fine.
4. On the VPS overview page, note the **IP address** (IPv4).
5. Leave Hostinger's own firewall open (or allow only 22, 80 and 443): the setup script turns on the server's firewall itself.
6. Turn on **2-step login** for the Hostinger account, which now holds both the domain and the server.

### 4. Point the domain at the server
In Cloudflare → DNS, add:
- `A` record, name `@`, value = the static IP, **Proxy status: DNS only (grey cloud)** for now
- `A` record, name `www`, same IP, DNS only

Grey cloud is needed so the server can get its https certificate first. You switch to orange in Part 3.

### 5. Backup storage away from the server: Cloudflare R2
In the same Cloudflare account: **R2 Object Storage → Activate R2**. Cloudflare asks for a card or PayPal to turn R2 on; nothing is charged while backups stay under the free 10 GB (JalLink's are a few MB each).
1. **Create bucket**, name `jallink-backups`, location Automatic, storage class **Standard**.
2. In the bucket's settings, add an **Object lifecycle rule**: delete objects after **30 days**.
3. **Manage API tokens → Create API token**: permission **Object Read & Write**, for that bucket only. Note the **Account ID**, **Access Key ID** and **Secret Access Key** (shown once) in your password manager. You type them into the setup in Part 2; never paste them in chat.

### 6. Alerts (free)
- **Phone alerts (ntfy):** install the free **ntfy** app and subscribe to a topic with a long, hard-to-guess name, e.g. `jallink-alerts-7f3k9q2m`. In Part 2 you put `https://ntfy.sh/<that name>` after `ALERT_URL=`. The server then alerts you if it hits an error, crashes, loses the database, a backup fails, or the weekly restore test fails (app errors at most one every 10 minutes).
- **UptimeRobot:** done after Part 2, see Part 3. It emails you if the whole server stops answering.

---

## Part 2: Run the setup (together)

1. Hostinger → VPS → **Manage** → **Browser terminal**. A terminal opens in your browser, signed in as root.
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
   - backups away from the server: `r2`, then the bucket and keys from Part 1 step 5. Keys are not shown on screen.
4. At the end the script prints **the backup key**. **Save it in your password manager now, and keep a printed copy somewhere safe.** Without it the backup copies in R2 can't be opened.
5. Alerts: `sudo nano /etc/jallink/env`. Paste the ntfy URL after `ALERT_URL=`, then save with Ctrl+O, Enter, Ctrl+X, and run `sudo systemctl restart jallink`.
6. Open `https://<domain>/admin` and sign in with your mobile number. The code is `1234` until SMS is set up. Fill in **Settings → Business details**.

---

## Part 3: Turn on Cloudflare protection (5 minutes)

1. Cloudflare → **SSL/TLS** → mode **Full (strict)**.
2. **SSL/TLS → Edge Certificates**: leave **Always Use HTTPS off**. The server already sends visitors to https, and keeping this off lets the certificate renew by itself. Turn on **Automatic HTTPS Rewrites**.
3. **DNS**: switch both records to **Proxied (orange cloud)**.
4. Check that `https://<domain>` still opens.
5. In the server terminal run `sudo jallink-lock-to-cloudflare`. After this, only Cloudflare can reach the website ports, so nobody can go around it. Run it again every few months; it refreshes Cloudflare's address list.
6. **UptimeRobot**: new monitor of type **Keyword** on `https://<domain>/health`, keyword `ok`, every 5 minutes. Add your email and phone as alert contacts.
7. Optional: Hostinger → VPS → **Overview** shows CPU, memory and disk; check it once a week at first.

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
- **Every hour:** the database is saved on the server (last 48 hours, plus one a day for 14 days). An encrypted copy goes to Cloudflare R2, which keeps 30 days.
- **Every week:** Hostinger's own backup of the whole server (free, kept by Hostinger).
- **Every Sunday:** the newest local backup **and** the newest outside copy are restored into a temporary database to prove they work. The result is in the backup log.

## If something goes really wrong

**Server broken or deleted**
Either restore Hostinger's weekly backup (VPS → Backups → Restore) and then the newest hourly backup over its database, or start clean:
1. Hostinger → VPS → **Reinstall** with Ubuntu 24.04 (same IP), then run Part 2 again.
2. Bring back the newest encrypted backup from R2 (you need the backup key you saved at setup in `/etc/jallink/backup.key`):
```
sudo rclone --config /etc/jallink/rclone.conf lsf offsite:<bucket>/jallink/ | sort | tail -1
sudo rclone --config /etc/jallink/rclone.conf copy offsite:<bucket>/jallink/<that file> /tmp/
sudo gpg --batch --passphrase-file /etc/jallink/backup.key -d -o /tmp/latest.dump /tmp/<that file>
```
3. Load it into the database (for a local hourly backup, use its path instead of `/tmp/latest.dump`):
```
sudo systemctl stop jallink
set -a; . /etc/jallink/env; set +a
pg_restore --clean --if-exists --no-owner -d "$DATABASE_URL" /tmp/latest.dump
sudo systemctl start jallink
```

**Hostinger account lost:** set up a new server with this guide, then restore from the outside copy:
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
