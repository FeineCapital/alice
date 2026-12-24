#!/bin/bash
# Builds Alice.app and installs it to ~/Applications, overwriting in place.
# "./build.sh test" builds only the command line test binary.
set -euo pipefail
cd "$(dirname "$0")"
unset SDKROOT
# Your own bundle id and certificate name can go in local.env, which is never committed.
[ -f local.env ] && . ./local.env
BUNDLE_ID="${BUNDLE_ID:-app.alice.mac}"; SIGN_ID="${SIGN_ID:-Alice Local Signing}"
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
SDK="$DEVELOPER_DIR/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk"
WORK="$HOME/Library/Caches/AliceBuild"; mkdir -p "$WORK"
FLAGS=(-swift-version 5 -sdk "$SDK" -target arm64-apple-macosx14.0 -suppress-warnings)
if [ "${1:-}" = test ]; then
  xcrun swiftc "${FLAGS[@]}" -Onone -D TESTCLI Sources/*.swift -o "$WORK/alice-test"
  exit
fi
APP="$WORK/stage"   # not named .app, so there is only ever one Alice app; not on the Desktop: Finder attributes there break signing
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/page" "$HOME/Applications"
xcrun swiftc "${FLAGS[@]}" -Osize -wmo Sources/*.swift -o "$APP/Contents/MacOS/Alice"
strip -x "$APP/Contents/MacOS/Alice"
cp Info.plist "$APP/Contents/Info.plist"
plutil -replace CFBundleIdentifier -string "$BUNDLE_ID" "$APP/Contents/Info.plist"
plutil -replace AliceSource -string "$PWD" "$APP/Contents/Info.plist"   # where "fix it" finds the code
cp page/*.js "$APP/Contents/Resources/page/"
cp AppIcon.icns "$APP/Contents/Resources/"
# A stable local signing identity keeps macOS permissions across rebuilds. Without one, sign ad hoc.
ID="$SIGN_ID"
security find-identity -p codesigning | grep -q "$ID" || ID="-"
codesign --force --sign "$ID" --identifier "$BUNDLE_ID" "$APP"
# Holds the Claude key. Built once and then left alone: rebuilding it would make macOS ask for the password again.
HELP="$HOME/Library/Application Support/Alice/keyhelper"
if [ ! -x "$HELP" ] && [ "$ID" != "-" ]; then
  mkdir -p "$(dirname "$HELP")"
  CERT=$(security find-certificate -c "$ID" -Z | awk '/SHA-1/{print tolower($3)}' | head -1)
  sed -e "s/__BUNDLE_ID__/$BUNDLE_ID/g" -e "s/__CERT__/$CERT/g" helper/keyhelper.swift > "$WORK/keyhelper.swift"
  xcrun swiftc "${FLAGS[@]}" -Osize "$WORK/keyhelper.swift" -o "$WORK/keyhelper"
  codesign --force --sign "$ID" --options runtime --identifier "$BUNDLE_ID.keyhelper" "$WORK/keyhelper"
  mv "$WORK/keyhelper" "$HELP"
fi
pkill -x Alice || true
for _ in $(seq 1 30); do pgrep -x Alice >/dev/null || break; sleep 0.1; done   # wait for the old copy to close
mkdir -p "$HOME/Applications/Alice.app"
rsync -a --delete "$APP/" "$HOME/Applications/Alice.app/"   # exact copy, old files do not linger
echo "Installed ~/Applications/Alice.app (signed: $ID)"
