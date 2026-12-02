#!/bin/sh
# `upaa update` (scripts/upaa-launcher.sh) against stand-ins for curl and for the app: which release it installs, from
# which installer and where, and that it downloads nothing when that release is already installed.
# Run by scripts/test.sh from the repository's root.
set -eu

launcher="$PWD/scripts/upaa-launcher.sh"
# realpath, because the launcher finds the app from its own real path (macOS's temporary folder is behind a link).
dir="$(realpath "$(mktemp -d "${TMPDIR:-/tmp}/upaa-update.XXXXXX")")"
trap 'rm -rf "$dir"' EXIT

app="$dir/Apps/upaa.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources/bin" "$dir/bin"
cp "$launcher" "$app/Contents/Resources/bin/upaa"
printf '#!/bin/sh\necho 0.13.0\n' > "$app/Contents/MacOS/upaa"
# Writes each address it is asked for to $dir/asked. The latest release is $LATEST, and an installer says what it got.
cat > "$dir/bin/curl" << EOF
#!/bin/sh
for arg; do url="\$arg"; done
echo "\$url" >> "$dir/asked"
case "\$url" in
  https://api.github.com/repos/Matuyuhi/upaa/releases/latest) printf '{\n  "tag_name": "%s",\n  "name": "x"\n}\n' "\$LATEST" ;;
  https://raw.githubusercontent.com/Matuyuhi/upaa/*/install.sh) echo 'echo "install \$UPAA_VERSION into \$UPAA_APP_DIR"' ;;
  *) exit 22 ;;
esac
EOF
chmod +x "$app/Contents/MacOS/upaa" "$app/Contents/Resources/bin/upaa" "$dir/bin/curl"

api=https://api.github.com/repos/Matuyuhi/upaa/releases/latest
raw=https://raw.githubusercontent.com/Matuyuhi/upaa

# Runs `upaa update` with these arguments and the latest release $1, and checks its output and the addresses it asked for.
check() {
  latest="$1" expected="$2" asked="$3"
  shift 3
  rm -f "$dir/asked"
  output="$(LATEST="$latest" PATH="$dir/bin:$PATH" "$app/Contents/Resources/bin/upaa" update "$@" 2>&1)" || true
  [ "$output" = "$expected" ] || { echo "update $*: printed '$output', expected '$expected'" >&2; exit 1; }
  got="$(cat "$dir/asked" 2> /dev/null || true)"
  [ "$got" = "$asked" ] || { echo "update $*: asked for '$got', expected '$asked'" >&2; exit 1; }
}

check v0.14.0 "install v0.14.0 into $dir/Apps" "$api
$raw/v0.14.0/install.sh"
check v0.13.0 "upaa v0.13.0 is already installed (upaa update --force installs it again)" "$api"
check v0.13.0 "install v0.13.0 into $dir/Apps" "$api
$raw/v0.13.0/install.sh" --force
check v0.14.0 "install v0.12.0 into $dir/Apps" "$raw/v0.12.0/install.sh" v0.12.0
check v0.14.0 "install v0.13.0 into $dir/Apps" "$raw/v0.13.0/install.sh" v0.13.0 --force
check v0.14.0 "upaa: not a release tag: ../main" "" ../main
check "" "upaa: not a release tag: " "$api"

echo "upaa update: passed"
