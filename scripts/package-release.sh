#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

VERSION="${VERSION:-0.1.0}"
APP_BUNDLE="$ROOT_DIR/dist/Stellarium Bridge.app"
ZIP_OUT="$ROOT_DIR/dist/StellariumBridge-${VERSION}-macOS.zip"
DMG_OUT="$ROOT_DIR/dist/StellariumBridge-${VERSION}-macOS.dmg"

"$ROOT_DIR/scripts/build-app.sh"

echo "==> Creating distributable ZIP archive..."
rm -f "$ZIP_OUT"
ditto -c -k --keepParent "$APP_BUNDLE" "$ZIP_OUT"
shasum -a 256 "$ZIP_OUT"

echo "==> Attempting DMG creation (requires disk-image attach capability)..."
rm -f "$DMG_OUT"
if hdiutil create -volname "Stellarium Bridge ${VERSION}" -srcfolder "$APP_BUNDLE" -ov -format UDZO "$DMG_OUT"; then
  shasum -a 256 "$DMG_OUT"
  echo "DMG created: $DMG_OUT"
else
  echo "Note: hdiutil DMG creation failed in this environment (expected inside restricted sandboxes). ZIP archive is ready: $ZIP_OUT"
fi

echo "==> Release packaging summary:"
echo "    App Bundle: $APP_BUNDLE"
echo "    ZIP:        $ZIP_OUT"
echo "    Signing:    $([[ "${CODESIGN_IDENTITY:--}" == "-" ]] && echo "Ad-hoc signed only; NOT Developer ID signed or notarized." || echo "Signed with ${CODESIGN_IDENTITY}; check notarytool separately.")"
