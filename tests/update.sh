#!/bin/sh
# `upaa update` (scripts/upaa-launcher.sh) against stand-ins for curl and for the app: which release it installs, from
# which installer and where, and that it downloads nothing when that release is already installed.
# Run by scripts/test.sh from the repository's root.
set -eu
# The launcher sets these for the installer, so none may come from outside.
unset UPAA_APP_DIR UPAA_VERSION

launcher="$PWD/scripts/upaa-launcher.sh"
# realpath, because the launcher finds the app from its own real path (macOS's temporary folder is behind a link).
dir="$(realpath "$(mktemp -d "${TMPDIR:-/tmp}/upaa-update.XXXXXX")")"
trap 'rm -rf "$dir"' EXIT

# Makes a stand-in app at $1 whose executable prints the version $2, or fails when $2 is empty.
make_app() {
  mkdir -p "$1/Contents/MacOS" "$1/Contents/Resources/bin"
  cp "$launcher" "$1/Contents/Resources/bin/upaa"
  if [ -n "$2" ]; then printf '#!/bin/sh\necho %s\n' "$2"; else printf '#!/bin/sh\nexit 1\n'; fi > "$1/Contents/MacOS/upaa"
  chmod +x "$1/Contents/MacOS/upaa" "$1/Contents/Resources/bin/upaa"
}

# Writes each address it is asked for to $dir/asked. The latest release is $LATEST, and an installer says what it got.
mkdir -p "$dir/bin"
cat > "$dir/bin/curl" << EOF
#!/bin/sh
for arg; do url="\$arg"; done
echo "\$url" >> "$dir/asked"
case "\$url" in
  https://api.github.com/repos/Matuyuhi/upaa/releases/latest) printf '{\n  "tag_name": "%s",\n  "name": "x"\n}\n' "\$LATEST" ;;
  https://raw.githubusercontent.com/Matuyuhi/upaa/*/install.sh) echo 'echo "install \$UPAA_VERSION into \${UPAA_APP_DIR:-default}"' ;;
  *) exit 22 ;;
esac
EOF
chmod +x "$dir/bin/curl"

api=https://api.github.com/repos/Matuyuhi/upaa/releases/latest
raw=https://raw.githubusercontent.com/Matuyuhi/upaa
app="$dir/Apps/upaa.app"

# Runs `upaa update` of app $1 with the latest release $2 and the arguments after $4, and checks that it printed $3 and
# asked for the addresses $4.
check() {
  at="$1" latest="$2" expected="$3" asked="$4"
  shift 4
  rm -f "$dir/asked"
  output="$(LATEST="$latest" PATH="$dir/bin:$PATH" "$at/Contents/Resources/bin/upaa" update "$@" 2>&1)" || true
  [ "$output" = "$expected" ] || { echo "update $*: printed '$output', expected '$expected'" >&2; exit 1; }
  got="$(cat "$dir/asked" 2> /dev/null || true)"
  [ "$got" = "$asked" ] || { echo "update $*: asked for '$got', expected '$asked'" >&2; exit 1; }
}

make_app "$app" 0.13.0
check "$app" v0.14.0 "install v0.14.0 into $dir/Apps" "$api
$raw/v0.14.0/install.sh"
check "$app" v0.13.0 "upaa v0.13.0 is already installed (upaa update --force installs it again)" "$api"
check "$app" v0.13.0 "install v0.13.0 into $dir/Apps" "$api
$raw/v0.13.0/install.sh" --force
check "$app" v0.14.0 "install v0.12.0 into $dir/Apps" "$raw/v0.12.0/install.sh" v0.12.0
check "$app" v0.14.0 "install v0.13.0 into $dir/Apps" "$raw/v0.13.0/install.sh" v0.13.0 --force
check "$app" v0.14.0 "upaa: not a release tag: ../main" "" ../main
check "$app" "" "upaa: not a release tag: " "$api"
check "$app" v0.14.0 "upaa: usage: upaa update [--force] [<tag>]" "" v0.12.0 v0.13.0
# A command that is not understood exits with 2, and one that fails with 1.
code=0
"$app/Contents/Resources/bin/upaa" update v0.12.0 v0.13.0 2> /dev/null || code=$?
[ "$code" = 2 ] || { echo "update with two tags: exit code $code, expected 2" >&2; exit 1; }
code=0
"$app/Contents/Resources/bin/upaa" update ../main 2> /dev/null || code=$?
[ "$code" = 1 ] || { echo "update ../main: exit code $code, expected 1" >&2; exit 1; }

# An app whose executable does not run is installed again.
make_app "$dir/Broken/upaa.app" ""
check "$dir/Broken/upaa.app" v0.13.0 "install v0.13.0 into $dir/Broken" "$api
$raw/v0.13.0/install.sh"

# A renamed copy, and one built in a checkout, go to install.sh's default place.
make_app "$dir/Apps/upaa 2.app" 0.13.0
check "$dir/Apps/upaa 2.app" v0.14.0 "install v0.14.0 into default" "$api
$raw/v0.14.0/install.sh"
make_app "$dir/checkout/build/upaa.app" 0.13.0
touch "$dir/checkout/build.zig.zon"
check "$dir/checkout/build/upaa.app" v0.14.0 "install v0.14.0 into default" "$api
$raw/v0.14.0/install.sh"

echo "upaa update: passed"
