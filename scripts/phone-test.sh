#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source tools-env.sh
mkdir -p .build/iphone-test
if [ -e .build/iphone-test/stop ]; then mv .build/iphone-test/stop ".build/iphone-test/done-$(date +%s)"; fi
(cd server && QUOTARING_IPHONE_TEST=1 QUOTARING_EMULATOR="$ROOT/.build/iphone-test" go test -count=1 -run TestEmulator -v) > .build/iphone-server.log 2>&1 &
pid=$!
trap 'touch .build/iphone-test/stop; wait "$pid"' EXIT
for i in {1..40}; do
  if [ -s .build/iphone-test/QuotaRing-test.png ]; then break; fi
  sleep .5
done
test -s .build/iphone-test/QuotaRing-test.png
(cd apple && xcodegen generate)
xcodebuild -project apple/QuotaRing.xcodeproj -scheme QuotaRingPhone -destination "platform=iOS Simulator,name=${SIMULATOR_NAME:-iPhone 17}" -derivedDataPath "$ROOT/.build/Derived-ios" CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual -parallel-testing-enabled NO test >.build/ios-checks.log 2>&1 || { grep -E '(error:|failed|skipped)' .build/ios-checks.log | tail -15; exit 1; }
grep -E '(passed |skipped|Executed |TEST SUCCEEDED)' .build/ios-checks.log | tail -10
