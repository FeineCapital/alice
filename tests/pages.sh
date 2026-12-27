#!/bin/bash
# pages.sh SECONDS START_URL args...: runs alice-test against a throwaway "Chrome for Testing" window in the background, never the user's Chrome.
# It never comes to the front, so nothing typed on this Mac can land in it.
cd "$(dirname "$0")/.."; LIMIT=$1 URL=$2; shift 2; ID=com.google.chrome.for.testing
W=$(mktemp -d); APP=$(ls -d ~/Library/Caches/ms-playwright/chromium-*/chrome-mac*/*.app | head -1)
mkdir -p "$W/Default"; echo '{"browser":{"allow_javascript_apple_events":true}}' > "$W/Default/Preferences"
open -g -n -a "$APP" --args --user-data-dir="$W" --no-first-run --no-default-browser-check --mute-audio --use-mock-keychain --window-size=1300,900 --disable-backgrounding-occluded-windows --disable-renderer-backgrounding --disable-background-timer-throttling --disable-features=CalculateNativeWinOcclusion "$URL"
for i in $(seq 1 40); do [ "$(osascript -e "tell application id \"$ID\" to return count of windows" 2>/dev/null)" -ge 1 ] 2>/dev/null && break; sleep 0.25; done; sleep 1
CHROME_ID=$ID perl -e 'alarm shift; exec @ARGV' "$LIMIT" ~/Library/Caches/AliceBuild/alice-test "$@"
pkill -f "user-data-dir=$W"
