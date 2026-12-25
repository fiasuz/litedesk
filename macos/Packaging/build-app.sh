#!/bin/bash
# Hand-assembles LiteDesk.app since this is a plain SPM package, not an Xcode
# project (swift package generate-xcodeproj is deprecated/removed in current
# toolchains). Produces macos/build/LiteDesk.app, macos/dist/LiteDesk-<version>-mac.zip
# and macos/dist/LiteDesk-<version>-mac.dmg (the usual "drag to Applications" image).
set -euo pipefail

VERSION="${1:-0.1.0}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MACOS_DIR="$(dirname "$SCRIPT_DIR")"

BUILD_DIR="$MACOS_DIR/build"
DIST_DIR="$MACOS_DIR/dist"
APP_DIR="$BUILD_DIR/LiteDesk.app"

echo "==> swift build -c release (universal: arm64 + x86_64)"
(cd "$MACOS_DIR" && swift build -c release --arch arm64 --arch x86_64)

BINARY_PATH="$MACOS_DIR/.build/apple/Products/Release/LiteDesk"
if [ ! -f "$BINARY_PATH" ]; then
    echo "error: release binary not found at $BINARY_PATH" >&2
    exit 1
fi

echo "==> assembling $APP_DIR"
rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"
cp "$BINARY_PATH" "$APP_DIR/Contents/MacOS/LiteDesk"
cp "$SCRIPT_DIR/Info.plist" "$APP_DIR/Contents/Info.plist"
cp "$SCRIPT_DIR/AppIcon.icns" "$APP_DIR/Contents/Resources/AppIcon.icns"
cp -R "$MACOS_DIR/LiteDesk/Resources/Fonts" "$APP_DIR/Contents/Resources/Fonts"
plutil -replace CFBundleShortVersionString -string "$VERSION" "$APP_DIR/Contents/Info.plist"
plutil -replace CFBundleVersion -string "$VERSION" "$APP_DIR/Contents/Info.plist"

echo "==> bundling cloudflared (Internet orqali ulash uchun)"
CACHE_DIR="$SCRIPT_DIR/.cache"
CLOUDFLARED_BASE_URL="https://github.com/cloudflare/cloudflared/releases/latest/download"
mkdir -p "$CACHE_DIR"

fetch_cloudflared_slice() {
    local arch="$1" # arm64 | amd64
    local tgz="$CACHE_DIR/cloudflared-darwin-${arch}.tgz"
    local bin="$CACHE_DIR/cloudflared-darwin-${arch}"
    if [ ! -f "$bin" ]; then
        # stderr, not stdout — this function's stdout is captured via $(...)
        # below and must contain only the final binary path.
        echo "    downloading cloudflared-darwin-${arch}.tgz" >&2
        curl -fL --retry 3 -o "$tgz" "$CLOUDFLARED_BASE_URL/cloudflared-darwin-${arch}.tgz"
        tar -xzf "$tgz" -C "$CACHE_DIR" cloudflared
        mv "$CACHE_DIR/cloudflared" "$bin"
    fi
    echo "$bin"
}

CF_ARM64_BIN="$(fetch_cloudflared_slice arm64)"
CF_AMD64_BIN="$(fetch_cloudflared_slice amd64)"
lipo -create -output "$APP_DIR/Contents/Resources/cloudflared" "$CF_ARM64_BIN" "$CF_AMD64_BIN"
chmod +x "$APP_DIR/Contents/Resources/cloudflared"

# Signing: Developer ID + hardened runtime when MACOS_SIGN_IDENTITY is set
# (e.g. "Developer ID Application: Name (TEAMID)"), ad-hoc otherwise. An
# ad-hoc build runs locally but Gatekeeper blocks it once downloaded.
SIGN_IDENTITY="${MACOS_SIGN_IDENTITY:-}"
if [ -n "$SIGN_IDENTITY" ]; then
    echo "==> signing with $SIGN_IDENTITY"
    codesign --sign "$SIGN_IDENTITY" --force --options runtime --timestamp \
        "$APP_DIR/Contents/Resources/cloudflared"
    codesign --sign "$SIGN_IDENTITY" --force --options runtime --timestamp "$APP_DIR"
else
    echo "==> ad-hoc signing (MACOS_SIGN_IDENTITY not set)"
    codesign --sign - --force --deep "$APP_DIR"
fi

echo "==> verifying signature"
codesign --verify --deep --strict --verbose=2 "$APP_DIR"

mkdir -p "$DIST_DIR"
ZIP_PATH="$DIST_DIR/LiteDesk-${VERSION}-mac.zip"
rm -f "$ZIP_PATH"
ditto -c -k --keepParent "$APP_DIR" "$ZIP_PATH"

# Notarization: either an App Store Connect API key (NOTARY_KEY_PATH +
# NOTARY_KEY_ID + NOTARY_ISSUER_ID, used in CI) or a profile stored with
# `xcrun notarytool store-credentials` (NOTARY_KEYCHAIN_PROFILE, handy locally).
NOTARY_ARGS=()
if [ -n "${NOTARY_KEY_PATH:-}" ]; then
    NOTARY_ARGS=(--key "$NOTARY_KEY_PATH" --key-id "$NOTARY_KEY_ID" --issuer "$NOTARY_ISSUER_ID")
elif [ -n "${NOTARY_KEYCHAIN_PROFILE:-}" ]; then
    NOTARY_ARGS=(--keychain-profile "$NOTARY_KEYCHAIN_PROFILE")
fi

if [ -n "$SIGN_IDENTITY" ] && [ ${#NOTARY_ARGS[@]} -gt 0 ]; then
    echo "==> notarizing (this usually takes a few minutes)"
    RESULT_PLIST="$BUILD_DIR/notary-result.plist"
    xcrun notarytool submit "$ZIP_PATH" "${NOTARY_ARGS[@]}" --wait --output-format plist > "$RESULT_PLIST"
    STATUS="$(/usr/libexec/PlistBuddy -c 'Print :status' "$RESULT_PLIST")"
    SUBMISSION_ID="$(/usr/libexec/PlistBuddy -c 'Print :id' "$RESULT_PLIST")"
    if [ "$STATUS" != "Accepted" ]; then
        echo "error: notarization finished with status '$STATUS'" >&2
        xcrun notarytool log "$SUBMISSION_ID" "${NOTARY_ARGS[@]}" >&2 || true
        exit 1
    fi

    echo "==> stapling the notarization ticket"
    xcrun stapler staple "$APP_DIR"
    rm -f "$ZIP_PATH"
    ditto -c -k --keepParent "$APP_DIR" "$ZIP_PATH"

    echo "==> Gatekeeper check"
    spctl --assess --type execute --verbose=2 "$APP_DIR"
elif [ -n "$SIGN_IDENTITY" ]; then
    echo "==> skipping notarization (no NOTARY_* credentials); Gatekeeper will still warn"
fi

# Disk image with the app next to an /Applications shortcut, so installing
# is the familiar drag-and-drop. Built after stapling so the app inside
# already carries its notarization ticket.
echo "==> building dmg"
DMG_PATH="$DIST_DIR/LiteDesk-${VERSION}-mac.dmg"
DMG_STAGING="$BUILD_DIR/dmg"
rm -rf "$DMG_STAGING" "$DMG_PATH"
mkdir -p "$DMG_STAGING"
ditto "$APP_DIR" "$DMG_STAGING/LiteDesk.app"
ln -s /Applications "$DMG_STAGING/Applications"
hdiutil create -volname "LiteDesk" -srcfolder "$DMG_STAGING" -fs HFS+ -format UDZO -ov "$DMG_PATH" >/dev/null
rm -rf "$DMG_STAGING"

if [ -n "$SIGN_IDENTITY" ]; then
    codesign --sign "$SIGN_IDENTITY" --force --timestamp "$DMG_PATH"
    if [ ${#NOTARY_ARGS[@]} -gt 0 ]; then
        echo "==> notarizing dmg"
        xcrun notarytool submit "$DMG_PATH" "${NOTARY_ARGS[@]}" --wait
        xcrun stapler staple "$DMG_PATH"
    fi
fi

echo "==> done: $APP_DIR"
echo "==> done: $ZIP_PATH"
echo "==> done: $DMG_PATH"
