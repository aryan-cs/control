#!/usr/bin/env bash
# Builds, signs and installs Control (built off Freefall) at ~/Applications/Control.app.
# The previous --install option is still accepted.
#
# Signing: set CODESIGN_IDENTITY to choose an identity. Otherwise the first valid
# "Apple Development" or "Developer ID Application" identity in your keychain is used, and
# failing that the app is signed ad hoc.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

APP_NAME="Control"
EXECUTABLE_NAME="Freefall"
BUNDLE_ID="app.freefall.mac"
VERSION="3.0.0"
BUILD_NUMBER="3"

BUILD_DIR="$ROOT/build"
ICON_SOURCE="$ROOT/Resources/AppIcon.icon"
MENU_BAR_ICON="$ROOT/Resources/MenuBarIcon.png"
ENTITLEMENTS="$ROOT/Resources/Freefall.entitlements"
INSTALL_DIR="$HOME/Applications"

usage() {
    echo "usage: $(basename "$0") [--install]"
    echo "  --install   install to ~/Applications (the default)"
}

for arg in "$@"; do
    case "$arg" in
        --install) : ;;
        -h|--help) usage; exit 0 ;;
        *) echo "error: unknown option: $arg" >&2; usage >&2; exit 2 ;;
    esac
done

for tool in swift codesign xcrun plutil security; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        echo "error: '$tool' not found. Install the Xcode command line tools: xcode-select --install" >&2
        exit 1
    fi
done

cd "$ROOT"

# --- Compile ---------------------------------------------------------------------------

echo "==> Building $APP_NAME (release)"
xcrun swift build -c release --product "$EXECUTABLE_NAME"
BIN_DIR="$(xcrun swift build -c release --show-bin-path)"
BINARY="$BIN_DIR/$EXECUTABLE_NAME"
if [[ ! -x "$BINARY" ]]; then
    echo "error: built binary not found at $BINARY" >&2
    exit 1
fi

# --- Bundle ----------------------------------------------------------------------------

mkdir -p "$BUILD_DIR" "$INSTALL_DIR"
stage="$(mktemp -d "$INSTALL_DIR/.freefall-build.XXXXXX")"
final_app="$INSTALL_DIR/$APP_NAME.app"
cleanup() {
    if [[ -d "$stage/previous" && ! -e "$final_app" ]]; then
        mv "$stage/previous" "$final_app" || return 1
    fi
    rm -rf "$stage"
}
trap cleanup EXIT
APP_DIR="$stage/$APP_NAME.app"
echo "==> Assembling $APP_NAME"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"
cp "$BINARY" "$APP_DIR/Contents/MacOS/$EXECUTABLE_NAME"
echo "==> Compiling light and dark app icon"
xcrun actool --compile "$APP_DIR/Contents/Resources" \
    --platform macosx --target-device mac --minimum-deployment-target 14.0 \
    --app-icon AppIcon \
    --output-partial-info-plist "$BUILD_DIR/AppIcon-info.plist" \
    "$ICON_SOURCE" > "$BUILD_DIR/AppIcon-actool-result.plist"
cp "$MENU_BAR_ICON" "$APP_DIR/Contents/Resources/MenuBarIcon.png"
# Generate and copy cursor resource
mkdir -p "$BUILD_DIR/cache/cursors"
if [[ ! -f "$BUILD_DIR/cache/cursors/cursor-white.png" && -f "$SCRIPT_DIR/make_cursor.swift" ]]; then
    xcrun swift "$SCRIPT_DIR/make_cursor.swift" "$BUILD_DIR/cache/cursors/cursor-white.png"
fi
if [[ -f "$BUILD_DIR/cache/cursors/cursor-white.png" ]]; then
    cp "$BUILD_DIR/cache/cursors/cursor-white.png" "$APP_DIR/Contents/Resources/cursor-white.png"
fi
printf 'APPL????' > "$APP_DIR/Contents/PkgInfo"

cat > "$APP_DIR/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key>
    <string>$BUNDLE_ID</string>
    <key>CFBundleName</key>
    <string>$APP_NAME</string>
    <key>CFBundleDisplayName</key>
    <string>$APP_NAME</string>
    <key>CFBundleExecutable</key>
    <string>$EXECUTABLE_NAME</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>$VERSION</string>
    <key>CFBundleVersion</key>
    <string>$BUILD_NUMBER</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIconName</key>
    <string>AppIcon</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
    <key>NSMicrophoneUsageDescription</key>
    <string>Control listens to your voice instructions when you turn on the microphone.</string>
    <key>NSSpeechRecognitionUsageDescription</key>
    <string>Control turns your speech into text on your Mac.</string>
    <key>NSScreenRecordingUsageDescription</key>
    <string>Control captures your screen so it can see what you are working on and act on your behalf.</string>
</dict>
</plist>
PLIST
plutil -lint -s "$APP_DIR/Contents/Info.plist"

# --- Sign ------------------------------------------------------------------------------

identity="${CODESIGN_IDENTITY:-}"
identity_label="$identity"
if [[ -z "$identity" ]]; then
    # Lines look like:  1) 0123...ABCD "Apple Development: Name (TEAMID)"
    # Revoked or otherwise broken certificates carry CSSMERR_* and are skipped.
    match="$(security find-identity -v -p codesigning 2>/dev/null \
        | grep -v 'CSSMERR' \
        | grep -E '"(Apple Development|Developer ID Application):' \
        | head -n 1)" || true
    if [[ -n "$match" ]]; then
        identity="$(awk '{ print $2 }' <<<"$match")"
        identity_label="$(sed -E 's/^[^"]*"(.*)"[^"]*$/\1/' <<<"$match")"
    fi
fi

if [[ -z "$identity" ]]; then
    identity="-"
    identity_label="ad hoc"
    echo "warning: no Apple Development or Developer ID identity found; signing ad hoc." >&2
    echo "warning: macOS ties privacy permissions to the signature, so with an ad hoc signature" >&2
    echo "warning: it will ask for Screen Recording, Accessibility and Microphone again after every rebuild." >&2
    echo "warning: Set CODESIGN_IDENTITY or create a free Apple Development certificate in Xcode to avoid this." >&2
fi

# Hardened runtime is required for notarization. Entitlements declare the permissions
# Control needs (microphone, input monitoring / Accessibility, screen capture).
codesign_args=(--force --deep --sign "$identity" --options runtime --timestamp)
if [[ -f "$ENTITLEMENTS" ]]; then
    codesign_args+=(--entitlements "$ENTITLEMENTS")
    echo "==> Signing with $identity_label (hardened runtime, entitlements: $ENTITLEMENTS)"
else
    echo "==> Signing with $identity_label (hardened runtime, no entitlements file)"
fi

codesign "${codesign_args[@]}" "$APP_DIR"
codesign --verify --deep --strict "$APP_DIR"

# Install the verified bundle on the same volume and discard the staging directory.
if [[ -e "$final_app" ]]; then
    mv "$final_app" "$stage/previous"
fi
mv "$APP_DIR" "$final_app"

echo
echo "Built $final_app"
echo "Run it with:"
echo "  open \"$final_app\""
echo "Control has no Dock icon. Press Control-Option-Space (the default shortcut) to show the command bar."
