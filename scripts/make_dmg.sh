#!/usr/bin/env bash
# Creates a distributable .dmg from the built Freefall.app.
#
#   scripts/make_dmg.sh                     # build DMG from ~/Applications/Freefall.app
#   scripts/make_dmg.sh --app /path/to.app  # build DMG from a specific .app
set -euo pipefail

APP_NAME="Freefall"
VERSION="3.0.0"
DMG_NAME="Freefall-${VERSION}.dmg"
INSTALL_DIR="$HOME/Applications"
APP_PATH="$INSTALL_DIR/$APP_NAME.app"
OUTPUT_DIR="$PWD/build/dist"

for arg in "$@"; do
    case "$arg" in
        --app=*) APP_PATH="${arg#*=}" ;;
        --app)   shift; APP_PATH="$1" ;;
        -h|--help)
            echo "usage: $(basename "$0") [--app <path>]"
            exit 0
            ;;
        *) echo "error: unknown option: $arg" >&2; exit 2 ;;
    esac
    shift || true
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
rm -f "$DMG_PATH" "$DMG_PATH.tmp"

echo "==> Creating disk image from $APP_PATH"
# Stage the app into a temp folder so the DMG contains just the .app.
stage="$(mktemp -d)"
cp -R "$APP_PATH" "$stage/$APP_NAME.app"

hdiutil create \
    -volname "$APP_NAME" \
    -srcfolder "$stage" \
    -ov \
    -format UDZO \
    -o "$DMG_PATH.tmp" > /dev/null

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
    codesign --sign "$identity" "$DMG_PATH.tmp"
fi

mv "$DMG_PATH.tmp" "$DMG_PATH"
rm -rf "$stage"

echo
echo "Created $DMG_PATH"
echo "Upload this to a GitHub Release (or any download location)."
