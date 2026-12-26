#!/usr/bin/env bash
# Puts a new test app on the website's download page (https://<your domain>/app).
#   1. On the laptop, build it: VS Code task "13. JalLink: build ONLINE APK to share".
#   2. Copy it to the server, e.g.:  scp -i <your Lightsail key> mobile/build/app/outputs/flutter-apk/app-release.apk ubuntu@<server IP>:~
#   3. On the server:  sudo jallink-publish-apk ~/app-release.apk 0.4.0
set -euo pipefail
[ "$(id -u)" = 0 ] || { echo "Run with sudo."; exit 1; }
SRC="${1:?Give the APK file, e.g. sudo jallink-publish-apk ~/app-release.apk 0.4.0}"
VER="${2:-}"
[ -f "$SRC" ] || { echo "No file at $SRC"; exit 1; }
head -c 4 "$SRC" | grep -q "PK" || { echo "$SRC is not an APK."; exit 1; }
DIR=/var/lib/jallink/download
install -d -m 755 -o jallink -g jallink "$DIR"
install -m 644 -o jallink -g jallink "$SRC" "$DIR/jallink.apk.new" && mv "$DIR/jallink.apk.new" "$DIR/jallink.apk"
printf '%s\n' "$VER" > "$DIR/version.txt"
echo "Published: $(du -h "$DIR/jallink.apk" | cut -f1), SHA-256 $(sha256sum "$DIR/jallink.apk" | cut -c1-16)…  Testers open https://<your domain>/app"
