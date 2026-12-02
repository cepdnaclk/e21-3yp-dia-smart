#!/usr/bin/env bash
# =============================================================================
# Build the Dia-Smart dashboard for local hosting.
#
#   bash local/scripts/build-frontend.sh web       # dist/ for the Docker "web" service
#   bash local/scripts/build-frontend.sh android   # exhibition APK -> local/dist/diasmart-exhibition.apk
#
# The android target overwrites dist/, so it rebuilds the web version at the
# end; the Docker image always gets the web build.
# Guide: docs/local-hosting/web-and-android.md
# =============================================================================
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
APP="$REPO_ROOT/frontend/web-dashboard"
OUT="$REPO_ROOT/local/dist"

build_web() {
  echo "==> Web build (mode: exhibition, API: same server /api/v1)"
  (cd "$APP" && npm run build -- --mode exhibition)
}

build_android() {
  echo "==> Android web bundle (mode: exhibition-android)"
  (cd "$APP" && npm run build -- --mode exhibition-android)

  echo "==> Capacitor sync (mixed content allowed for the laptop's http API)"
  (cd "$APP" && DIASMART_LOCAL=1 npx cap sync android)

  echo "==> Gradle debug APK (first run downloads Android libraries)"
  (cd "$APP/android" && ./gradlew assembleDebug)

  mkdir -p "$OUT"
  cp "$APP/android/app/build/outputs/apk/debug/app-debug.apk" "$OUT/diasmart-exhibition.apk"
  echo "APK: $OUT/diasmart-exhibition.apk"

  # dist/ now holds the Android bundle; restore the web build for Docker.
  build_web
}

case "${1:-}" in
  web) build_web ;;
  android) build_android ;;
  *) echo "Usage: bash local/scripts/build-frontend.sh web|android" >&2; exit 1 ;;
esac
