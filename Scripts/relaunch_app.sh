#!/bin/zsh
set -euo pipefail

APP_NAME="Tasktip"
APP_PATH="/Users/admin/Dev/Solo/taskbar/dist/Tasktip.app"

osascript -e "tell application \"$APP_NAME\" to quit" >/dev/null 2>&1 || true

for _ in {1..30}; do
  running="$(osascript -e "application \"$APP_NAME\" is running" 2>/dev/null || echo false)"
  if [[ "$running" != "true" ]]; then
    break
  fi
  sleep 0.2
done

open -na "$APP_PATH"
