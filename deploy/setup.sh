#!/usr/bin/env bash
# JalLink server setup for a fresh Ubuntu 24.04 server (Hostinger VPS, AWS Lightsail, DigitalOcean …).
# Run once, as root:   sudo bash setup.sh
# It asks a few questions, then installs everything. Safe to run again: it skips what is done.
set -euo pipefail

say()  { printf '\n\033[1;36m== %s\033[0m\n' "$*"; }
ask()  { local q="$1" d="${2:-}" a; read -r -p "$q${d:+ [$d]}: " a; echo "${a:-$d}"; }
die()  { printf '\033[1;31m%s\033[0m\n' "$*" >&2; exit 1; }

[ "$(id -u)" = 0 ] || die "Run as root: sudo bash setup.sh"
grep -q 'Ubuntu 24' /etc/os-release || echo "Note: tested on Ubuntu 24.04. Continuing anyway."

APP_DIR=/opt/jallink
ENV_DIR=/etc/jallink
ENV_FILE=$ENV_DIR/env
BACKUP_DIR=/var/backups/jallink

say "A few questions"
DOMAIN=$(ask "Domain for JalLink (its DNS A record must point to this server), e.g. jallink.in")
[ -n "$DOMAIN" ] || die "A domain is needed for https."
EMAIL=$(ask "Email for the https certificate notices")
REPO=$(ask "Git repository to deploy" "https://github.com/RitulKevadiya17/Jal.git")
BRANCH=$(ask "Branch" "main")
DB_MODE=$(ask "Database: 'local' (on this server) or 'managed' (you paste the provider's connection string)" "local")
ADMIN_PHONE=$(ask "Your mobile number for the first admin login (10 digits)")
[[ "$ADMIN_PHONE" =~ ^[6-9][0-9]{9}$ ]] || die "Enter a 10-digit mobile number."

say "System updates, firewall and automatic security updates"
export DEBIAN_FRONTEND=noninteractive
apt-get update -y
apt-get upgrade -y
apt-get install -y curl git ufw unattended-upgrades ca-certificates gnupg debian-keyring debian-archive-keyring apt-transport-https postgresql-client rclone fail2ban
dpkg-reconfigure -f noninteractive unattended-upgrades
ufw allow OpenSSH >/dev/null; ufw allow 80/tcp >/dev/null; ufw allow 443/tcp >/dev/null
ufw --force enable
systemctl enable --now fail2ban

say "Node.js 22"
if ! command -v node >/dev/null || [ "$(node -p 'process.versions.node.split(".")[0]')" -lt 22 ]; then
  curl -fsSL https://deb.nodesource.com/setup_22.x | bash -
  apt-get install -y nodejs
fi
node -v

say "Caddy (https with free certificates that renew by themselves)"
if ! command -v caddy >/dev/null; then
  curl -1sLf 'https://dl.cloudsmith.io/public/caddy/stable/gpg.key' | gpg --dearmor -o /usr/share/keyrings/caddy-stable-archive-keyring.gpg
  curl -1sLf 'https://dl.cloudsmith.io/public/caddy/stable/debian.deb.txt' > /etc/apt/sources.list.d/caddy-stable.list
  apt-get update -y && apt-get install -y caddy
fi

say "App user and code"
id jallink >/dev/null 2>&1 || useradd --system --home "$APP_DIR" --shell /usr/sbin/nologin jallink
if [ ! -d "$APP_DIR/.git" ]; then
  echo "If the repository is private, git asks for your GitHub username and a personal access token (not your password)."
  git clone --branch "$BRANCH" "$REPO" "$APP_DIR"
fi
chown -R jallink:jallink "$APP_DIR"
git config --global --add safe.directory "$APP_DIR"

say "Database"
mkdir -p "$ENV_DIR"; chmod 750 "$ENV_DIR"
if [ ! -f "$ENV_FILE" ]; then
  if [ "$DB_MODE" = "local" ]; then
    apt-get install -y postgresql
    DB_PASS=$(openssl rand -hex 24)
    sudo -u postgres psql -v ON_ERROR_STOP=1 -c "CREATE ROLE jallink LOGIN PASSWORD '$DB_PASS'" 2>/dev/null || sudo -u postgres psql -c "ALTER ROLE jallink PASSWORD '$DB_PASS'"
    sudo -u postgres psql -c "CREATE DATABASE jallink OWNER jallink" 2>/dev/null || true
    DATABASE_URL="postgresql://jallink:$DB_PASS@127.0.0.1:5432/jallink"
  else
    echo "Paste the connection string from your database provider (it is not shown on screen)."
    read -r -s -p "DATABASE_URL: " DATABASE_URL; echo
    [[ "$DATABASE_URL" == postgres* ]] || die "That doesn't look like a postgres:// connection string."
  fi
  psql "$DATABASE_URL" -c 'select 1' >/dev/null || die "Could not connect to the database. Check the connection string and that this server is allowed to connect."
  # Backups need pg_dump of the same (or newer) major version as the database server.
  PGV=$(psql "$DATABASE_URL" -Atc "select current_setting('server_version_num')::int / 10000")
  if [ "$PGV" -gt "$(pg_dump --version | grep -oE '[0-9]+' | head -1)" ]; then
    install -d /usr/share/postgresql-common/pgdg
    curl -fsSL -o /usr/share/postgresql-common/pgdg/apt.postgresql.org.asc https://www.postgresql.org/media/keys/ACCC4CF8.asc
    echo "deb [signed-by=/usr/share/postgresql-common/pgdg/apt.postgresql.org.asc] https://apt.postgresql.org/pub/repos/apt $(. /etc/os-release; echo "$VERSION_CODENAME")-pgdg main" > /etc/apt/sources.list.d/pgdg.list
    apt-get update -y && apt-get install -y "postgresql-client-$PGV"
  fi
  umask 077
  cat > "$ENV_FILE" <<ENV
# JalLink server settings. Only root and the app can read this file. Never commit it.
NODE_ENV=production
PORT=8080
DATABASE_URL=$DATABASE_URL
JWT_SECRET=$(openssl rand -hex 32)
ADMIN_OWNER_PHONE=$ADMIN_PHONE
PG_POOL=10

# --- Turn services on by filling these in, then: sudo systemctl restart jallink ---
# SMS and login codes (MSG91; needs DLT-approved templates)
MSG91_AUTH_KEY=
MSG91_OTP_TEMPLATE=
MSG91_DELIVERY_TEMPLATE=
# Payments (Razorpay) and partner payouts (RazorpayX)
RAZORPAY_KEY_ID=
RAZORPAY_KEY_SECRET=
RAZORPAYX_KEY_ID=
RAZORPAYX_KEY_SECRET=
RAZORPAYX_ACCOUNT=
# Phone notifications (Firebase): the service-account JSON on ONE line
FCM_SERVICE_ACCOUNT=
# Optional: Google Maps for address lookup (otherwise OpenStreetMap)
GOOGLE_MAPS_KEY=
# Optional: phone alerts for server errors, e.g. https://ntfy.sh/<your-secret-topic-name>
ALERT_URL=
ENV
  chown root:jallink "$ENV_FILE"; chmod 640 "$ENV_FILE"
  echo "Saved $ENV_FILE"
else
  echo "$ENV_FILE already exists, keeping it."
fi

say "Service (starts on boot, restarts if it stops)"
install -m 644 "$APP_DIR/deploy/jallink.service" /etc/systemd/system/jallink.service
systemctl daemon-reload
systemctl enable --now jallink
sleep 3
systemctl --no-pager --lines=5 status jallink || true

say "https for $DOMAIN"
CF_IPS=$( (curl -fsS https://www.cloudflare.com/ips-v4; echo; curl -fsS https://www.cloudflare.com/ips-v6) | tr '\n' ' ' | tr -s ' ')
[ -n "$CF_IPS" ] || CF_IPS="private_ranges"
sed -e "s/{{DOMAIN}}/$DOMAIN/g" -e "s/{{EMAIL}}/$EMAIL/g" -e "s#{{CF_IPS}}#$CF_IPS#" "$APP_DIR/deploy/Caddyfile" > /etc/caddy/Caddyfile
caddy validate --config /etc/caddy/Caddyfile >/dev/null || die "The https settings are not valid. Check /etc/caddy/Caddyfile"
# The check above runs as root and can create the log file as root; Caddy runs as its own user.
install -d -o caddy -g caddy /var/log/caddy; chown -R caddy:caddy /var/log/caddy
systemctl reload caddy || systemctl restart caddy

say "Backups: every hour on this server, plus an encrypted copy away from the server"
mkdir -p "$BACKUP_DIR"; chmod 700 "$BACKUP_DIR"
if [ ! -f "$ENV_DIR/backup.key" ]; then
  umask 077; openssl rand -base64 48 > "$ENV_DIR/backup.key"; chmod 600 "$ENV_DIR/backup.key"
  NEW_KEY=1
fi
OFFSITE=$(ask "Copy backups away from the server to: 'r2' (Cloudflare R2), 'b2' (Backblaze) or 'none' for now" "r2")
if [ "$OFFSITE" != "none" ] && [ ! -f "$ENV_DIR/rclone.conf" ]; then
  BUCKET=$(ask "Bucket name")
  if [ "$OFFSITE" = "b2" ]; then
    KEYID=$(ask "Backblaze application key ID")
    read -r -s -p "Backblaze application key (not shown): " APPKEY; echo
    printf '[offsite]\ntype = b2\naccount = %s\nkey = %s\nhard_delete = false\n' "$KEYID" "$APPKEY" > "$ENV_DIR/rclone.conf"
  else
    ACC=$(ask "Cloudflare account ID")
    KEYID=$(ask "R2 access key ID")
    read -r -s -p "R2 secret access key (not shown): " APPKEY; echo
    printf '[offsite]\ntype = s3\nprovider = Cloudflare\naccess_key_id = %s\nsecret_access_key = %s\nendpoint = https://%s.r2.cloudflarestorage.com\nno_check_bucket = true\n' "$KEYID" "$APPKEY" "$ACC" > "$ENV_DIR/rclone.conf"
  fi
  chmod 600 "$ENV_DIR/rclone.conf"
  grep -q '^OFFSITE_BUCKET=' "$ENV_FILE" || echo "OFFSITE_BUCKET=$BUCKET" >> "$ENV_FILE"
  rclone --config "$ENV_DIR/rclone.conf" lsd "offsite:$BUCKET" >/dev/null || die "Could not reach the bucket. Check the keys and bucket name, then run setup again."
fi
grep -q '^BACKUP_PING_URL=' "$ENV_FILE" || cat >> "$ENV_FILE" <<ENV

# Optional: a healthchecks.io ping URL. If backups stop for 2 hours, it emails you.
BACKUP_PING_URL=
ENV
install -m 755 "$APP_DIR/deploy/backup.sh" /usr/local/bin/jallink-backup
install -m 755 "$APP_DIR/deploy/restore-test.sh" /usr/local/bin/jallink-restore-test
install -m 755 "$APP_DIR/deploy/update.sh" /usr/local/bin/jallink-update
install -m 755 "$APP_DIR/deploy/lock-to-cloudflare.sh" /usr/local/bin/jallink-lock-to-cloudflare
install -m 755 "$APP_DIR/deploy/launch-cleanup.sh" /usr/local/bin/jallink-launch-cleanup
install -m 755 "$APP_DIR/deploy/publish-apk.sh" /usr/local/bin/jallink-publish-apk
install -d -m 755 -o jallink -g jallink /var/lib/jallink/download
timedatectl set-timezone Asia/Kolkata || true
cat > /etc/cron.d/jallink <<CRON
# JalLink: database backup every hour (and copy away from the server), restore test every Sunday at 4 AM (server time = India)
5 * * * * root /usr/local/bin/jallink-backup >> /var/log/jallink-backup.log 2>&1
0 4 * * 0 root /usr/local/bin/jallink-restore-test >> /var/log/jallink-backup.log 2>&1
CRON
cat > /etc/logrotate.d/jallink <<ROT
/var/log/jallink-backup.log /var/log/caddy/jallink.log {
  weekly
  rotate 8
  compress
  missingok
  notifempty
}
ROT
systemctl restart cron || true
/usr/local/bin/jallink-backup || echo "First backup failed; check /var/log/jallink-backup.log"

say "Checking"
for i in $(seq 1 20); do curl -fsS "https://$DOMAIN/health" >/dev/null 2>&1 && break; sleep 3; done
if curl -fsS "https://$DOMAIN/health"; then
  echo; echo "Done. JalLink is live at https://$DOMAIN   Admin: https://$DOMAIN/admin"
else
  echo "The app runs but https://$DOMAIN isn't answering yet. Usually the domain's DNS doesn't point here yet."
  echo "Check:  curl -s localhost:8080/health   and   journalctl -u caddy -n 50"
fi
echo "Updates later:  sudo jallink-update"
if [ "${NEW_KEY:-0}" = 1 ]; then
  echo
  echo "================ IMPORTANT: backup key ================"
  echo "Backups are encrypted with this key. Without it they can't be opened."
  echo "Save it in your password manager now (and a printed copy somewhere safe):"
  echo
  cat "$ENV_DIR/backup.key"
  echo "========================================================"
fi
