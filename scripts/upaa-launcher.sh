#!/bin/sh
# upaa command. It lives at Contents/Resources/bin/upaa in the .app, and the installer links it from a location on PATH.
#   upaa            Open the app
#   upaa update     Reinstall the latest release
#   upaa update <tag>  Install that release where this app is, with its own installer (the app's Update and Restart)
#   upaa <args...>  Pass arguments to the app executable (such as --version)
set -eu

SELF="$(realpath "$0")"
# A download that stalls this many seconds fails (the same in install.sh).
STALL=30
APP="${SELF%/Contents/Resources/bin/upaa}"

case "${1:-}" in
  "")
    exec open "$APP"
    ;;
  update)
    tag="${2:-}"
    # Fetched first, so that a failed download fails the command instead of running an empty script.
    installer="$(curl -fsSL --proto '=https' --connect-timeout "$STALL" --speed-limit 1 --speed-time "$STALL" \
      "https://raw.githubusercontent.com/Matuyuhi/upaa/${tag:-main}/install.sh")"
    if [ -n "$tag" ]; then
      UPAA_VERSION="$tag"
      UPAA_APP_DIR="$(dirname "$APP")"
      export UPAA_VERSION UPAA_APP_DIR
    fi
    printf '%s\n' "$installer" | sh
    ;;
  *)
    exec "$APP/Contents/MacOS/upaa" "$@"
    ;;
esac
