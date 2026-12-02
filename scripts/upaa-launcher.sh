#!/bin/sh
# upaa command. It lives at Contents/Resources/bin/upaa in the .app, and the installer links it from a location on PATH.
#   upaa                          Open the app
#   upaa update [--force] [<tag>] Install that release (default: the latest) where this app is, with that release's own
#                                 installer. Does nothing when this app is already that version, unless --force. The
#                                 app's Update and Restart runs it with the tag.
#   upaa <args...>                Pass arguments to the app executable (such as --version)
set -eu

SELF="$(realpath "$0")"
REPO=Matuyuhi/upaa
# A download that stalls this many seconds fails (the same in install.sh).
STALL=30
APP="${SELF%/Contents/Resources/bin/upaa}"

fail() {
  echo "upaa: $1" >&2
  exit 1
}

fetch() {
  curl -fsSL --proto '=https' --connect-timeout "$STALL" --speed-limit 1 --speed-time "$STALL" "$@"
}

case "${1:-}" in
  "")
    exec open "$APP"
    ;;
  update)
    shift
    force=
    tag=
    for arg; do
      case "$arg" in
        --force) force=1 ;;
        *) tag="$arg" ;;
      esac
    done
    if [ -z "$tag" ]; then
      # The latest release, as the app's update check asks for it (UpdateCheck.swift). Fetched into a variable first, so
      # that a failed request fails the command.
      release="$(fetch "https://api.github.com/repos/$REPO/releases/latest")"
      tag="$(printf '%s\n' "$release" | sed -n 's/.*"tag_name": *"\([^"]*\)".*/\1/p')"
    fi
    # The tag goes into the installer's address, so only a release's name passes.
    case "$tag" in
      *[!0-9A-Za-z.-]*) fail "not a release tag: $tag" ;;
      v[0-9]*) ;;
      *) fail "not a release tag: $tag" ;;
    esac
    installed="v$("$APP/Contents/MacOS/upaa" --version)"
    if [ "$tag" = "$installed" ] && [ -z "$force" ]; then
      echo "upaa $installed is already installed (upaa update --force installs it again)"
      exit 0
    fi
    # Fetched first, so that a failed download fails the command instead of running an empty script.
    installer="$(fetch "https://raw.githubusercontent.com/$REPO/$tag/install.sh")"
    UPAA_VERSION="$tag"
    UPAA_APP_DIR="$(dirname "$APP")"
    export UPAA_VERSION UPAA_APP_DIR
    printf '%s\n' "$installer" | sh
    ;;
  *)
    exec "$APP/Contents/MacOS/upaa" "$@"
    ;;
esac
