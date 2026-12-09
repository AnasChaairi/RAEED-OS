#!/usr/bin/env bash
# Builds the web version of RAEED OS (the iPhone Home Screen app) into build/web.
#
#   FIREBASE_WEB_APP_ID=1:765815959359:web:xxxx FIREBASE_VAPID_KEY=Bxxxx tool/build_web.sh
#
# Both values come from the Firebase console (project raeed-os): Project settings → Your
# apps → the web app's App ID, and Cloud Messaging → Web Push certificates → Key pair.
# Without them the web app works but sends no notifications.
set -euo pipefail
cd "$(dirname "$0")/.."

: "${FIREBASE_WEB_APP_ID:=}"
: "${FIREBASE_VAPID_KEY:=}"

flutter build web --release --no-web-resources-cdn \
  --dart-define=FIREBASE_WEB_APP_ID="$FIREBASE_WEB_APP_ID" \
  --dart-define=FIREBASE_VAPID_KEY="$FIREBASE_VAPID_KEY"

# The service worker reads the same web app id.
sed -i.bak "s|appId: \"[^\"]*\"|appId: \"$FIREBASE_WEB_APP_ID\"|" build/web/firebase-config.js
rm -f build/web/firebase-config.js.bak

if [ -z "$FIREBASE_WEB_APP_ID" ] || [ -z "$FIREBASE_VAPID_KEY" ]; then
  echo "Built without notifications (FIREBASE_WEB_APP_ID / FIREBASE_VAPID_KEY not set)."
fi
echo "Web app ready in app/build/web. Deploy: firebase deploy --only hosting (from app/)."
