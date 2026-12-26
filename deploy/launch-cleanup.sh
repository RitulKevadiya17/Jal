#!/usr/bin/env bash
# Launch day: remove all test data so the live service starts empty. Takes a backup first.
#   sudo jallink-launch-cleanup              (keeps JalLink managers)
#   sudo jallink-launch-cleanup --managers   (also removes managers made for testing)
set -euo pipefail
[ "$(id -u)" = 0 ] || { echo "Run with sudo."; exit 1; }
set -a; . /etc/jallink/env; set +a
if [ "${ALLOW_TEST_CLOCK:-0}" = "1" ]; then
  echo "ALLOW_TEST_CLOCK=1 is set in /etc/jallink/env. Set it to 0 first (testers could move the clock), then run this again."
  exit 1
fi
echo "1/3 Backup before cleanup"
/usr/local/bin/jallink-backup
echo "2/3 Cleanup"
systemctl stop jallink
trap 'systemctl start jallink' EXIT
sudo -u jallink --preserve-env=DATABASE_URL node /opt/jallink/backend/api/src/tools/launch-cleanup.js "$@"
echo "3/3 Starting JalLink again"
