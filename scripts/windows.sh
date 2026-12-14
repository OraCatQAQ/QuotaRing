#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source tools-env.sh
(cd server && GOOS=windows GOARCH=amd64 CGO_ENABLED=0 go build -trimpath -ldflags '-s -w' -o ../dist/QuotaRing-Windows.exe .)
install -m 644 licenses/go-qrcode.txt dist/go-qrcode-LICENSE.txt
