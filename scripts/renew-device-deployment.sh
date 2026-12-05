#!/usr/bin/env bash
# Keep the free Personal Team build installed on Joe's iPhone.
#
# Cron runs this on a few-day cadence (configured in the user's crontab).
# The script still only renews after the provisioning profile from the last
# successful install has expired. Building before then can make Xcode reuse the
# same seven-day profile instead of issuing a new one.

set -Eeu
set -o pipefail

export PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"

ROOT="/Users/joe/skim"
DEVICE_ID="${SKIM_DEVICE_UDID:-00008140-001C28661142801C}"
APP="$ROOT/build/dd/Build/Products/Debug-iphoneos/Skim.app"
STATE_ROOT="$ROOT/build/device-renewal"
STATE_DIR="$STATE_ROOT/$DEVICE_ID"
EXPIRATION_FILE="$STATE_DIR/installed-profile-expiration-epoch"
LOCK_DIR="$STATE_DIR/lock"
TELEGRAM_ROOT="/Users/joe/telegram-lib"
TELEGRAM_ENABLED="${SKIM_TELEGRAM_NOTIFY:-1}"

mkdir -p "$STATE_DIR"

timestamp() {
  date '+%Y-%m-%d %H:%M:%S %Z'
}

notify_failure() {
  [[ "$TELEGRAM_ENABLED" == "1" ]] || return 0
  local body="$1"
  (
    cd "$TELEGRAM_ROOT"
    set -a
    source .env
    set +a
    npm run telegram -- notify \
      --title "Skim device renewal failed" \
      --body "$body" \
      --severity error \
      --source codex
  ) >/dev/null 2>&1 || true
}

handle_error() {
  local command="$1"
  local line="$2"
  local code="$3"
  local msg="Skim device renewal failed at line ${line} with exit code ${code}: ${command}. Check /Users/joe/Library/Logs/skim-device-renewal.log"
  echo "[$(timestamp)] ERROR: ${msg}"
  notify_failure "$msg"
  exit "$code"
}

trap 'handle_error "$BASH_COMMAND" "${BASH_LINENO[0]}" "$?"' ERR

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

echo "[$(timestamp)] Skim profile is expired or unrecorded; checking device availability."

# This also establishes the CoreDevice tunnel when the phone is reachable over
# Wi-Fi. If it is unavailable, cron will try again on the next scheduled run.
if ! xcrun devicectl device info apps --device "$DEVICE_ID" >/dev/null 2>&1; then
  echo "[$(timestamp)] Device is unavailable; leaving the existing install untouched."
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
