#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")"

if ! command -v xcodegen &>/dev/null; then
  echo "XcodeGen non trovato. Installa con: brew install xcodegen"
  exit 1
fi

xcodegen generate

CONFIG="${1:-Debug}"
xcodebuild \
  -scheme BookOCRAgent \
  -configuration "$CONFIG" \
  -destination 'platform=macOS' \
  build

APP_PATH=$(find ~/Library/Developer/Xcode/DerivedData -name 'BookOCRAgent.app' -path '*Build/Products/*' | head -1)

if [[ -n "$APP_PATH" ]]; then
  echo ""
  echo "Build completata: $APP_PATH"
  echo "Per avviare: open \"$APP_PATH\""
fi
