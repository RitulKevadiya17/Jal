#!/usr/bin/env bash
# Weekly check that backups can really be restored: the newest local backup AND the newest
# encrypted copy away from the server. Restores into a temporary database, counts rows, removes it.
set -Eeuo pipefail
set -a; . /etc/jallink/env; set +a
alert() { [ -n "${ALERT_URL:-}" ] && curl -fsS -m 10 --retry 3 -H "Title: JalLink restore test failed" -H "Priority: high" -d "$1" "$ALERT_URL" >/dev/null || true; }
trap 'alert "The weekly restore test failed on $(hostname). See /var/log/jallink-backup.log"' ERR
T=jallink_restore_test
check() {
  local f="$1" label="$2"
  sudo -u postgres dropdb --if-exists "$T"
  sudo -u postgres createdb "$T"
  sudo -u postgres pg_restore --no-owner --dbname="$T" < "$f"
  local n; n=$(sudo -u postgres psql -At -d "$T" -c "select (select count(*) from users)||' users, '||(select count(*) from plans)||' plans, '||(select count(*) from deliveries)||' deliveries'")
  sudo -u postgres dropdb "$T"
  echo "$(date '+%F %T') restore test ok ($label): $n"
}
if ! systemctl is-active --quiet postgresql; then
  echo "$(date '+%F %T') restore test skipped: no local PostgreSQL (managed database: use the provider's restore check)"; exit 0
fi
F=$(ls -1t /var/backups/jallink/jallink-*.dump 2>/dev/null | head -1)
[ -n "$F" ] || { echo "$(date '+%F %T') restore test FAILED: no local backup"; alert "No local backup found for the restore test."; exit 1; }
check "$F" "local $(basename "$F")"
if [ -f /etc/jallink/rclone.conf ] && [ -n "${OFFSITE_BUCKET:-}" ]; then
  R=$(rclone --config /etc/jallink/rclone.conf lsf "offsite:$OFFSITE_BUCKET/jallink/" | sort | tail -1)
  [ -n "$R" ] || { echo "$(date '+%F %T') restore test FAILED: no offsite backup"; alert "No offsite backup found for the restore test."; exit 1; }
  TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
  rclone --config /etc/jallink/rclone.conf copy "offsite:$OFFSITE_BUCKET/jallink/$R" "$TMP/" --quiet
  gpg --batch --quiet --passphrase-file /etc/jallink/backup.key -d -o "$TMP/r.dump" "$TMP/$R"
  check "$TMP/r.dump" "offsite $R"
fi
