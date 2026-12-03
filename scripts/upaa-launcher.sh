#!/bin/sh
# upaa command. It lives at Contents/Resources/bin/upaa in the .app, and the installer links it from a location on PATH.
#   upaa                          Open the app
#   upaa update [--force] [<tag>] Install that release (default: the latest) where this app is, with that release's own
#                                 installer (in install.sh's default place for a renamed copy or one built in a
#                                 checkout). Does nothing when this app is already that version, unless --force. The
#                                 app's Update and Restart runs it with the tag.
#   upaa <args...>                Pass arguments to the app executable (such as --version)
set -eu

SELF="$(realpath "$0")"
REPO=Matuyuhi/upaa
# A download that stalls this many seconds fails (the same in install.sh).
STALL=30
APP="${SELF%/Contents/Resources/bin/upaa}"

# A failure exits with 1, and a command that is not understood with 2, as the commands that go to the app
# (RemoteControl.usageCode).
USAGE_CODE=2

fail() {
  echo "upaa: $1" >&2
  exit "${2:-1}"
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
        *)
          [ -z "$tag" ] || fail "usage: upaa update [--force] [<tag>]" "$USAGE_CODE"
          tag="$arg"
          ;;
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
    # An app whose executable does not run gives no version, so it is installed again.
    if [ -z "$force" ] && [ "$tag" = "v$("$APP/Contents/MacOS/upaa" --version 2> /dev/null)" ]; then
      echo "upaa $tag is already installed (upaa update --force installs it again)"
      exit 0
    fi
    # Fetched first, so that a failed download fails the command instead of running an empty script.
    installer="$(fetch "https://raw.githubusercontent.com/$REPO/$tag/install.sh")"
    UPAA_VERSION="$tag"
    export UPAA_VERSION
    # Where this app is, as UpdateCheck.canInstall: unless it is named otherwise than install.sh names it, or it is the
    # one scripts/build-app.sh builds in a checkout, which a release would replace. Then install.sh's default.
    if [ "${APP##*/}" = upaa.app ] && [ ! -f "$(dirname "$(dirname "$APP")")/build.zig.zon" ]; then
      UPAA_APP_DIR="$(dirname "$APP")"
      export UPAA_APP_DIR
    fi
    printf '%s\n' "$installer" | sh
    ;;
  *)
    exec "$APP/Contents/MacOS/upaa" "$@"
    ;;
esac
