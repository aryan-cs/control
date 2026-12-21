#!/usr/bin/env bash
# Builds Control, quits any running copy, and opens the new build.
#
#   scripts/run.sh             build and open ~/Applications/Control.app
#   scripts/run.sh --install   install to ~/Applications and open that copy
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP_NAME="Control"
PROCESS_NAME="Freefall"

"$SCRIPT_DIR/build_app.sh" "$@"

app="$HOME/Applications/$APP_NAME.app"

if pgrep -x "$PROCESS_NAME" >/dev/null 2>&1; then
    echo "==> Stopping the running $APP_NAME"
    pkill -x "$PROCESS_NAME" || true
    # Give it up to 3 seconds to exit before forcing it.
    for _ in $(seq 1 30); do
        pgrep -x "$PROCESS_NAME" >/dev/null 2>&1 || break
        sleep 0.1
    done
    if pgrep -x "$PROCESS_NAME" >/dev/null 2>&1; then
        pkill -9 -x "$PROCESS_NAME" || true
        sleep 0.2
    fi
fi

echo "==> Opening $app"
open "$app"
