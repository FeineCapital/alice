#!/bin/bash
# Builds Alice.app and installs it to ~/Applications, overwriting in place.
# "./build.sh test" builds only the command line test binary. "./build.sh release" makes dist/Alice.dmg for other people.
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
REL=""; [ "${1:-}" = release ] && { REL="$WORK/release"; BUNDLE_ID=app.alice.mac; rm -rf "$WORK/release"; }
APP="$WORK/stage"   # not named .app, so there is only ever one Alice app; not on the Desktop: Finder attributes there break signing
[ -n "$REL" ] && APP="$REL/dmg/Alice.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/page" "$HOME/Applications"
xcrun swiftc "${FLAGS[@]}" -Osize -wmo Sources/*.swift -o "$APP/Contents/MacOS/Alice"
strip -x "$APP/Contents/MacOS/Alice"
cp Info.plist "$APP/Contents/Info.plist"
plutil -replace CFBundleIdentifier -string "$BUNDLE_ID" "$APP/Contents/Info.plist"
[ -n "$REL" ] || plutil -replace AliceSource -string "$PWD" "$APP/Contents/Info.plist"   # where "fix it" finds the code
[ -n "${REPORT_URL:-}" ] && plutil -replace AliceReports -string "$REPORT_URL" "$APP/Contents/Info.plist"   # where "Report a bug" goes; only in local.env, never in the source
cp page/*.js "$APP/Contents/Resources/page/"
cp AppIcon.icns "$APP/Contents/Resources/"
# A stable local signing identity keeps macOS permissions across rebuilds. Without one, sign ad hoc.
ID="$SIGN_ID"
security find-identity -p codesigning | grep -q "$ID" || ID="-"
# Holds the Claude key. Built once and then left alone: rebuilding it would make macOS ask for the password again.
HELP="$HOME/Library/Application Support/Alice/keyhelper"; [ -n "$REL" ] && HELP="$HOME/Library/Application Support/Alice/release-keyhelper"
if [ ! -x "$HELP" ] && [ "$ID" != "-" ]; then
  mkdir -p "$(dirname "$HELP")"
  CERT=$(security find-certificate -c "$ID" -Z | awk '/SHA-1/{print tolower($3)}' | head -1)
  sed -e "s/__BUNDLE_ID__/$BUNDLE_ID/g" -e "s/__CERT__/$CERT/g" helper/keyhelper.swift > "$WORK/keyhelper.swift"
  xcrun swiftc "${FLAGS[@]}" -Osize "$WORK/keyhelper.swift" -o "$WORK/keyhelper"
  codesign --force --sign "$ID" --options runtime --identifier "$BUNDLE_ID.keyhelper" "$WORK/keyhelper"
  mv "$WORK/keyhelper" "$HELP"
fi
if [ -n "$REL" ]; then
  [ "$ID" = "-" ] && { echo "A release needs a signing certificate. Run ./make-signing.sh first."; exit 1; }
  mkdir -p "$APP/Contents/Helpers" dist; cp "$HELP" "$APP/Contents/Helpers/keyhelper"
  codesign --force --sign "$ID" --identifier "$BUNDLE_ID" "$APP"
  codesign --verify --deep --strict "$APP"
  ln -s /Applications "$REL/dmg/Applications"
  cp "packaging/How to open Alice.txt" "$REL/dmg/"
  hdiutil create -quiet -volname Alice -srcfolder "$REL/dmg" -format UDZO -ov dist/Alice.dmg
  rm -rf "$WORK/release"
  echo "Made dist/Alice.dmg"; exit
fi
codesign --force --sign "$ID" --identifier "$BUNDLE_ID" "$APP"
pkill -x Alice || true
for _ in $(seq 1 30); do pgrep -x Alice >/dev/null || break; sleep 0.1; done   # wait for the old copy to close
mkdir -p "$HOME/Applications/Alice.app"
rsync -a --delete "$APP/" "$HOME/Applications/Alice.app/"   # exact copy, old files do not linger
echo "Installed ~/Applications/Alice.app (signed: $ID)"
# Something of your own to run after an install, such as keeping statistics. Set in local.env.
if [ -n "${AFTER_INSTALL:-}" ]; then nohup sh -c "$AFTER_INSTALL" >"$WORK/after-install.log" 2>&1 & fi
