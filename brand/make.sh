#!/bin/bash
# Draws Alice's logos, icons, banners and templates.
#   ./brand/make.sh                                        everything
#   ./brand/make.sh post "Headline" "A short line"         one image with your words (post, square or story; add light for the light one)
set -euo pipefail
cd "$(dirname "$0")"
T="${TMPDIR:-/tmp}/alice-brand"; mkdir -p "$T"
[ -d /Applications/Xcode.app ] && { unset SDKROOT; export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer; }
if [ ! -x "$T/kit" ] || [ tool/main.swift -nt "$T/kit" ] || [ tool/Kit.swift -nt "$T/kit" ]; then xcrun --sdk macosx swiftc -swift-version 5 -suppress-warnings tool/*.swift -o "$T/kit"; fi
"$T/kit" "$PWD" "$@"
