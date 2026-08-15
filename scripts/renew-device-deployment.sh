#!/usr/bin/env bash
# Keep the free Personal Team build installed on Joe's iPhone.
#
# Cron runs this frequently, but the script only builds after the provisioning
# profile from the last successful install has expired. Building before then can
# make Xcode reuse that same seven-day profile instead of issuing a new one.

set -euo pipefail

export PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"

ROOT="/Users/joe/skim"
DEVICE_ID="00008140-001C28661142801C"
APP="$ROOT/build/dd/Build/Products/Debug-iphoneos/Skim.app"
STATE_DIR="$ROOT/build/device-renewal"
EXPIRATION_FILE="$STATE_DIR/installed-profile-expiration-epoch"
LOCK_DIR="$STATE_DIR/lock"

mkdir -p "$STATE_DIR"

# Prevent overlapping builds if a previous cron invocation is still running.
if ! mkdir "$LOCK_DIR" 2>/dev/null; then
  exit 0
fi
trap 'rmdir "$LOCK_DIR"' EXIT

now="$(date +%s)"
installed_expiration="0"
if [[ -f "$EXPIRATION_FILE" ]]; then
  read -r installed_expiration < "$EXPIRATION_FILE" || installed_expiration="0"
fi

if [[ "$installed_expiration" =~ ^[0-9]+$ ]] && (( now < installed_expiration )); then
  exit 0
fi

timestamp() {
  date '+%Y-%m-%d %H:%M:%S %Z'
}

echo "[$(timestamp)] Skim profile is expired or unrecorded; checking iPhone availability."

# This also establishes the CoreDevice tunnel when the phone is reachable over
# Wi-Fi. If it is unavailable, cron will try again in 15 minutes.
if ! xcrun devicectl device info apps --device "$DEVICE_ID" >/dev/null 2>&1; then
  echo "[$(timestamp)] iPhone is unavailable; leaving the existing install untouched."
  exit 0
fi

cd "$ROOT"
xcodegen generate
scripts/deploy-device.sh

profile="$APP/embedded.mobileprovision"
expiration_iso="$(security cms -D -i "$profile" 2>/dev/null | plutil -extract ExpirationDate raw -o - -)"
expiration_epoch="$(date -j -f '%Y-%m-%dT%H:%M:%SZ' "$expiration_iso" '+%s')"

temporary_state="$EXPIRATION_FILE.tmp.$$"
printf '%s\n' "$expiration_epoch" > "$temporary_state"
mv "$temporary_state" "$EXPIRATION_FILE"

echo "[$(timestamp)] Skim renewed through $expiration_iso."
