#!/usr/bin/env bash
# Hourly database backup: saved on this server (last 48 hours + one a day for 14 days),
# encrypted, and copied outside AWS when an offsite bucket is set up.
set -euo pipefail
set -a; . /etc/jallink/env; set +a
DIR=/var/backups/jallink; mkdir -p "$DIR"
STAMP=$(date +%Y%m%d-%H%M)
F="$DIR/jallink-$STAMP.dump"
trap 'rm -f "$F.part" "$F.gpg"' EXIT
pg_dump --format=custom --no-owner --no-privileges "$DATABASE_URL" -f "$F.part"
mv "$F.part" "$F"; chmod 600 "$F"
# Encrypted copy (AES-256). The key is in /etc/jallink/backup.key; keep a copy in your password manager.
gpg --batch --yes --quiet --symmetric --cipher-algo AES256 --passphrase-file /etc/jallink/backup.key -o "$F.gpg" "$F"
chmod 600 "$F.gpg"
if [ -f /etc/jallink/rclone.conf ] && [ -n "${OFFSITE_BUCKET:-}" ]; then
  rclone --config /etc/jallink/rclone.conf copy "$F.gpg" "offsite:$OFFSITE_BUCKET/jallink/" --quiet
  where="here and outside AWS"
else
  where="here only (no offsite bucket yet)"
fi
rm -f "$F.gpg"
# Keep: everything from the last 48 hours, plus the 02:05 backup of each of the last 14 days.
find "$DIR" -name 'jallink-*.dump' -mmin +2880 ! -name 'jallink-*-0205.dump' -delete
find "$DIR" -name 'jallink-*-0205.dump' -mtime +14 -delete
echo "$(date '+%F %T') backup ok: $(basename "$F") ($(du -h "$F" | cut -f1)), saved $where"
[ -n "${BACKUP_PING_URL:-}" ] && curl -fsS -m 10 --retry 3 "$BACKUP_PING_URL" >/dev/null || true
