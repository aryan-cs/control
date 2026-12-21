#!/usr/bin/env bash
# Creates a distributable .dmg from the built Control.app.
#
#   scripts/make_dmg.sh                     # build DMG from ~/Applications/Control.app
#   scripts/make_dmg.sh --app /path/to.app  # build DMG from a specific .app
set -euo pipefail

APP_NAME="Control"
VERSION="3.0.0"
DMG_NAME="Control-${VERSION}.dmg"
INSTALL_DIR="$HOME/Applications"
APP_PATH="$INSTALL_DIR/$APP_NAME.app"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OUTPUT_DIR="$SCRIPT_DIR/../build/dist"

while [[ $# -gt 0 ]]; do
    case "$1" in
        --app=*) APP_PATH="${1#*=}"; shift ;;
        --app)   APP_PATH="$2"; shift 2 ;;
        -h|--help)
            echo "usage: $(basename "$0") [--app <path>]"
            exit 0
            ;;
        *) echo "error: unknown option: $1" >&2; exit 2 ;;
    esac
done

if [[ ! -d "$APP_PATH" ]]; then
    echo "error: app not found at $APP_PATH" >&2
    echo "       Build it first: scripts/build_app.sh" >&2
    exit 1
fi

for tool in hdiutil codesign; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        echo "error: '$tool' not found" >&2
        exit 1
    fi
done

mkdir -p "$OUTPUT_DIR"
DMG_PATH="$OUTPUT_DIR/$DMG_NAME"

# Remove any previous DMG so hdiutil doesn't fail.
rm -f "$DMG_PATH"

echo "==> Creating disk image from $APP_PATH"
# Stage the app plus an Applications symlink so users can drag Control into Applications.
stage="$(mktemp -d)"
cp -R "$APP_PATH" "$stage/$APP_NAME.app"
ln -s /Applications "$stage/Applications"

hdiutil create \
    -volname "$APP_NAME" \
    -srcfolder "$stage" \
    -ov \
    -format UDZO \
    -o "$DMG_PATH" > /dev/null

# Sign the DMG if a code signing identity is available.
identity="${CODESIGN_IDENTITY:-}"
if [[ -z "$identity" ]]; then
    match="$(security find-identity -v -p codesigning 2>/dev/null \
        | grep -v 'CSSMERR' \
        | grep -E '"(Apple Development|Developer ID Application):' \
        | head -n 1)" || true
    if [[ -n "$match" ]]; then
        identity="$(awk '{ print $2 }' <<<"$match")"
    fi
fi

if [[ -n "$identity" ]]; then
    echo "==> Signing DMG with $identity"
    codesign --sign "$identity" "$DMG_PATH"
fi

rm -rf "$stage"

echo
echo "Created $DMG_PATH"
echo "Upload this to a GitHub Release (or any download location)."
