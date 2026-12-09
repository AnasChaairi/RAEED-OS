#!/usr/bin/env bash
# Builds the web version of RAEED OS (the iPhone Home Screen app) into build/web.
#
#   FIREBASE_WEB_APP_ID=1:765815959359:web:xxxx FIREBASE_VAPID_KEY=Bxxxx tool/build_web.sh
#
# Both have defaults (lib/config.dart, web/firebase-config.js) for the web app
# "RAEED OS Web" in project raeed-os; set them only to use another Firebase web app.
set -euo pipefail
cd "$(dirname "$0")/.."

: "${FIREBASE_WEB_APP_ID:=}"
: "${FIREBASE_VAPID_KEY:=}"

defines=()
[ -n "$FIREBASE_WEB_APP_ID" ] && defines+=(--dart-define=FIREBASE_WEB_APP_ID="$FIREBASE_WEB_APP_ID")
[ -n "$FIREBASE_VAPID_KEY" ] && defines+=(--dart-define=FIREBASE_VAPID_KEY="$FIREBASE_VAPID_KEY")

flutter build web --release --no-web-resources-cdn "${defines[@]}"

# The service worker reads the same web app id.
if [ -n "$FIREBASE_WEB_APP_ID" ]; then
  sed -i.bak "s|appId: \"[^\"]*\"|appId: \"$FIREBASE_WEB_APP_ID\"|" build/web/firebase-config.js
  rm -f build/web/firebase-config.js.bak
fi
echo "Web app ready in app/build/web. Deploy: firebase deploy --only hosting (from app/)."
