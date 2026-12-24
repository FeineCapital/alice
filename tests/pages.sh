#!/bin/bash
# pages.sh SECONDS START_URL args...: runs alice-test against a throwaway "Chrome for Testing" window, never the user's Chrome.
cd "$(dirname "$0")/.."; LIMIT=$1 URL=$2; shift 2
W=$(mktemp -d); C=$(ls -d ~/Library/Caches/ms-playwright/chromium-*/chrome-mac*/*.app/Contents/MacOS/* | head -1)
mkdir -p "$W/Default"; echo '{"browser":{"allow_javascript_apple_events":true}}' > "$W/Default/Preferences"
"$C" --user-data-dir="$W" --no-first-run --no-default-browser-check --mute-audio --use-mock-keychain --window-size=1300,900 "$URL" >/dev/null 2>&1 & CP=$!
sleep 4
CHROME_ID=com.google.chrome.for.testing perl -e 'alarm shift; exec @ARGV' "$LIMIT" ~/Library/Caches/AliceBuild/alice-test "$@"
kill $CP; wait $CP 2>/dev/null
