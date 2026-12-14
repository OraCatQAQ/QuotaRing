#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p dist/预览 .build
xcrun swiftc -parse-as-library -module-cache-path .build/SwiftModules -D WIDGET_CHECK apple/Shared/Quota.swift apple/Widget/Rings.swift scripts/WidgetCheck.swift -o .build/check-widget
.build/check-widget
