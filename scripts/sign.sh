#!/bin/bash
# Firma l'app per distribuzione personale (richiede Developer ID nel Keychain).
# Uso: ./scripts/sign.sh [/path/to/BookOCRAgent.app]

set -euo pipefail

APP="${1:-}"
if [[ -z "$APP" ]]; then
  APP=$(find ~/Library/Developer/Xcode/DerivedData -name 'BookOCRAgent.app' -path '*/Release/*' 2>/dev/null | head -1)
fi

if [[ -z "$APP" || ! -d "$APP" ]]; then
  echo "App non trovata. Esegui prima: ./build.sh Release"
  exit 1
fi

IDENTITY="${SIGN_IDENTITY:-Developer ID Application}"

echo "Firma: $APP"
codesign --force --deep --options runtime \
  --entitlements "$(dirname "$0")/../BookOCRAgent/BookOCRAgent.entitlements" \
  --sign "$IDENTITY" \
  "$APP"

echo "Verifica firma..."
codesign --verify --deep --strict "$APP"
spctl --assess --type execute "$APP" || echo "Nota: spctl fallisce senza notarizzazione."

echo "Fatto: $APP"
