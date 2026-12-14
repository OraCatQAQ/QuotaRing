#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source tools-env.sh
target="${1:-mac}"
if [ "$target" = mac ]; then
  (cd server && go build -trimpath -ldflags '-s -w' -o ../.build/QuotaBridge .)
  scheme=QuotaRing
  platform='platform=macOS'
  options=(CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual)
elif [ "$target" = ios ]; then
  scheme=QuotaRingPhone
  platform='generic/platform=iOS Simulator'
  options=(CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual)
elif [ "$target" = iphone ]; then
  scheme=QuotaRingPhone
  platform='generic/platform=iOS'
  options=(CODE_SIGNING_ALLOWED=NO)
else
  echo 'mac | ios | iphone'; exit 1
fi
(cd apple && xcodegen generate)
xcodebuild -project apple/QuotaRing.xcodeproj -scheme "$scheme" -configuration Release -destination "$platform" -derivedDataPath "$ROOT/.build/Derived-$target" "${options[@]}" build > ".build/xcode-$target.log" 2>&1 || { grep -E 'error:|warning:|FAILED' ".build/xcode-$target.log" | tail -30; exit 1; }
if [ "$target" = mac ]; then
  ditto ".build/Derived-mac/Build/Products/Release/$scheme.app" "dist/$scheme.app"
  # Xcode can skip signing the parent during an incremental Go-only change.
  codesign --force --sign - --options runtime --timestamp=none "dist/$scheme.app"
  codesign --verify --deep --strict "dist/$scheme.app"
  ditto -c -k --keepParent "dist/$scheme.app" "dist/QuotaRing-Mac.zip"
elif [ "$target" = ios ]; then
  ditto -c -k --keepParent ".build/Derived-ios/Build/Products/Release-iphonesimulator/$scheme.app" "dist/QuotaRing-iOS-Simulator.zip"
fi
tail -3 ".build/xcode-$target.log"
