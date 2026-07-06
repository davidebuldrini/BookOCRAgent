#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")"

if ! command -v xcodegen &>/dev/null; then
  echo "XcodeGen not found. Install with: brew install xcodegen"
  exit 1
fi

if [[ ! -f local.yml ]] || ! grep -q 'DEVELOPMENT_TEAM:' local.yml 2>/dev/null; then
  echo "Tip: cp local.yml.example local.yml and set your Apple Team ID for stable code signing."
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
  echo "Build complete: $APP_PATH"
  echo "To launch: open \"$APP_PATH\""
fi
