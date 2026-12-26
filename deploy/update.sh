#!/usr/bin/env bash
# Deploy the newest code from GitHub. If the new version doesn't start, it goes back to the old one.
#   sudo jallink-update
set -euo pipefail
cd /opt/jallink
OLD=$(git rev-parse HEAD)
/usr/local/bin/jallink-backup
sudo -u jallink git fetch --quiet origin
sudo -u jallink git reset --hard --quiet "origin/$(git rev-parse --abbrev-ref HEAD)"
NEW=$(git rev-parse HEAD)
[ "$OLD" = "$NEW" ] && { echo "Already up to date ($NEW)."; exit 0; }
echo "Updating $OLD -> $NEW"
sudo -u jallink node backend/api/test/rules.test.js
systemctl restart jallink
for i in $(seq 1 15); do curl -fsS localhost:8080/health >/dev/null 2>&1 && { echo "Updated and running."; git log --oneline -1; exit 0; }; sleep 2; done
echo "New version did not start. Going back to $OLD."
sudo -u jallink git reset --hard --quiet "$OLD"
systemctl restart jallink
journalctl -u jallink -n 40 --no-pager
exit 1
