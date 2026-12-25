#!/usr/bin/env bash
# Full release: database setup -> API (Cloudflare Worker) -> APK build -> download website.
# Usage: DATABASE_URL='postgresql://...neon.tech/...' ./publish.sh
# Re-run any time to ship a new version (bump version in app/pubspec.yaml first).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
: "${DATABASE_URL:?Set DATABASE_URL to the Neon connection string}"
SECRETS="$ROOT/SECRETS.txt"
if [ ! -f "$SECRETS" ]; then
  { echo "ADMIN_EMAIL="; echo "JWT_SECRET=$(openssl rand -hex 32)"; } > "$SECRETS"
  chmod 600 "$SECRETS"
fi
source "$SECRETS"
ADMIN_EMAIL="${ADMIN_EMAIL:-}" # staff Gmail address(es), comma separated

# Cloudflare: deploy to the client's account (token in .cf-token-client), not whatever wrangler is logged in as.
if [ -f "$ROOT/.cf-token-client" ]; then
  export CLOUDFLARE_API_TOKEN="$(cat "$ROOT/.cf-token-client")"
  export CLOUDFLARE_ACCOUNT_ID="${CLOUDFLARE_ACCOUNT_ID:-9c820b253257b8c8992413247e766b3c}"
fi

echo "==> 1/4 Database tables + staff"
cd "$ROOT/backend"
DATABASE_URL="$DATABASE_URL" ADMIN_EMAIL="$ADMIN_EMAIL" node setup-db.js

echo "==> 2/4 API on Cloudflare Workers"
printf '%s' "$DATABASE_URL" | npx wrangler secret put DATABASE_URL >/dev/null
printf '%s' "$JWT_SECRET" | npx wrangler secret put JWT_SECRET >/dev/null
printf '%s' "${ADMIN_EMAIL:- }" | npx wrangler secret put ADMIN_EMAIL >/dev/null
# Push notifications: Firebase service account key (downloaded from the Firebase console)
if [ -f "$ROOT/.fcm-service-account.json" ]; then
  npx wrangler secret put FCM_SERVICE_ACCOUNT < "$ROOT/.fcm-service-account.json" >/dev/null && echo "Push notifications: on"
else
  echo "Push notifications: off (no .fcm-service-account.json)"
fi
API_URL=$(npx wrangler deploy 2>&1 | tee /dev/stderr | grep -oE 'https://[a-z0-9.-]+\.workers\.dev' | head -1)
echo "API: $API_URL"
for i in $(seq 1 20); do curl -fsS "$API_URL/api/health" && break; sleep 2; done; echo

echo "==> 3/4 Android app"
cd "$ROOT/app"
VER=$(grep '^version:' pubspec.yaml | sed -E 's/version: *([^+]+).*/\1/')
SITE_URL=$(cat "$ROOT/deploy/.site-url" 2>/dev/null || echo "https://bloodbank-app.bloodbanknepal.workers.dev")
flutter build apk --release --split-per-abi --target-platform android-arm,android-arm64 \
  --dart-define=API_URL="$API_URL" --dart-define=SITE_URL="$SITE_URL" --dart-define=APP_VERSION="$VER"
OUT=build/app/outputs/flutter-apk
DL="$ROOT/website/public/downloads"
mkdir -p "$DL"
cp "$OUT/app-arm64-v8a-release.apk" "$DL/bloodbank.apk"
cp "$OUT/app-armeabi-v7a-release.apk" "$DL/bloodbank-armv7.apk"
SIZE=$(du -m "$DL/bloodbank.apk" | cut -f1)
SHA64=$(shasum -a 256 "$DL/bloodbank.apk" | cut -d' ' -f1)
SHA32=$(shasum -a 256 "$DL/bloodbank-armv7.apk" | cut -d' ' -f1)
printf '{"version":"%s","size":"%s MB","api":"%s","sha256":"%s","sha256_armv7":"%s"}\n' "$VER" "$SIZE" "$API_URL" "$SHA64" "$SHA32" > "$DL/version.json"

echo "==> 4/4 Download website"
sed -i.bak -E "s#<span id=\"ver\">[^<]*</span>#<span id=\"ver\">$VER</span>#" "$ROOT/website/public/index.html" && rm -f "$ROOT/website/public/index.html.bak"
cd "$ROOT/website"
npx wrangler deploy 2>&1 | tee /dev/stderr | grep -oE 'https://[a-z0-9.-]+\.workers\.dev' | head -1 > "$ROOT/deploy/.site-url"
echo "Website: $(cat "$ROOT/deploy/.site-url")"
