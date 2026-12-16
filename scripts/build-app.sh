#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

APP_NAME="Stellarium Bridge"
APP_BUNDLE="$ROOT_DIR/dist/${APP_NAME}.app"
BUNDLE_ID="${BUNDLE_ID:-io.github.eboily.stellarium-bridge}"
VERSION="${VERSION:-0.1.0}"
BUILD_NUMBER="${BUILD_NUMBER:-1}"
CODESIGN_IDENTITY="${CODESIGN_IDENTITY:--}"
ARCH_FLAGS=()

if [[ "${UNIVERSAL_BINARY:-0}" == "1" ]]; then
  ARCH_FLAGS=(--arch arm64 --arch x86_64)
fi

export HOME="${HOME_OVERRIDE:-/tmp/swift-home}"
export TMPDIR="${TMPDIR_OVERRIDE:-/tmp}"
export CLANG_MODULE_CACHE_PATH="${CLANG_CACHE_OVERRIDE:-/tmp/clang-cache}"
mkdir -p "$HOME" "$CLANG_MODULE_CACHE_PATH" "$ROOT_DIR/dist"

echo "==> Building release binaries (${APP_NAME} v${VERSION})..."
swift build --disable-sandbox -c release "${ARCH_FLAGS[@]}" --product StellariumBridgeApp
swift build --disable-sandbox -c release "${ARCH_FLAGS[@]}" --product stellarium-bridge

BIN_DIR="$(swift build --disable-sandbox -c release "${ARCH_FLAGS[@]}" --show-bin-path)"
APP_BIN="$BIN_DIR/StellariumBridgeApp"
CLI_BIN="$BIN_DIR/stellarium-bridge"

if [[ ! -x "$APP_BIN" ]] || [[ ! -x "$CLI_BIN" ]]; then
  echo "Error: Expected release binaries in $BIN_DIR" >&2
  exit 1
fi

echo "==> Generating AppIcon.icns..."
swift "$ROOT_DIR/scripts/generate_app_icon.swift" "$ROOT_DIR/dist/AppIcon.icns"

echo "==> Assembling $APP_BUNDLE..."
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"

cp "$APP_BIN" "$APP_BUNDLE/Contents/MacOS/StellariumBridgeApp"
cp "$CLI_BIN" "$APP_BUNDLE/Contents/MacOS/stellarium-bridge"
cp "$ROOT_DIR/dist/AppIcon.icns" "$APP_BUNDLE/Contents/Resources/AppIcon.icns"
chmod +x "$APP_BUNDLE/Contents/MacOS/StellariumBridgeApp" "$APP_BUNDLE/Contents/MacOS/stellarium-bridge"

cat > "$APP_BUNDLE/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleDisplayName</key>
    <string>${APP_NAME}</string>
    <key>CFBundleExecutable</key>
    <string>StellariumBridgeApp</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>${BUNDLE_ID}</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>${APP_NAME}</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${BUILD_NUMBER}</string>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.education</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSHumanReadableCopyright</key>
    <string>Copyright © 2026 Edouard Boily. MIT License.</string>
    <key>NSLocalNetworkUsageDescription</key>
    <string>Stellarium Bridge connects to Stellarium Desktop's Remote Control HTTP server on your local machine or local network.</string>
    <key>NSAppTransportSecurity</key>
    <dict>
        <key>NSAllowsLocalNetworking</key>
        <true/>
    </dict>
    <key>CFBundleURLTypes</key>
    <array>
        <dict>
            <key>CFBundleTypeRole</key>
            <string>Viewer</string>
            <key>CFBundleURLName</key>
            <string>${BUNDLE_ID}.stellarium</string>
            <key>CFBundleURLSchemes</key>
            <array>
                <string>stellarium</string>
            </array>
        </dict>
        <dict>
            <key>CFBundleTypeRole</key>
            <string>Viewer</string>
            <key>CFBundleURLName</key>
            <string>${BUNDLE_ID}.bridge</string>
            <key>CFBundleURLSchemes</key>
            <array>
                <string>stellarium-bridge</string>
            </array>
        </dict>
    </array>
</dict>
</plist>
PLIST

printf 'APPL????' > "$APP_BUNDLE/Contents/PkgInfo"

echo "==> Validating Info.plist..."
plutil -lint "$APP_BUNDLE/Contents/Info.plist"

echo "==> Signing app bundle (identity: ${CODESIGN_IDENTITY})..."
if [[ "$CODESIGN_IDENTITY" == "-" ]]; then
  codesign --force --deep --sign - "$APP_BUNDLE"
else
  codesign --force --deep --options runtime --timestamp --sign "$CODESIGN_IDENTITY" "$APP_BUNDLE"
fi

codesign --verify --deep --strict "$APP_BUNDLE"
echo "==> Built and verified: $APP_BUNDLE"
echo "    Signing status: $([[ "$CODESIGN_IDENTITY" == "-" ]] && echo "ad-hoc signed (not Developer ID signed, not notarized)" || echo "signed with $CODESIGN_IDENTITY (notarization separate)")"
