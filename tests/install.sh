#!/bin/sh
# install.sh with a release of its own in a temporary folder: that it puts the app and the command in place, also when
# another install puts its app there at the same moment, as when two upaas update (#614).
# Run by scripts/test.sh from the repository's root.
set -eu
unset UPAA_VERSION

dir="$(realpath "$(mktemp -d "${TMPDIR:-/tmp}/upaa-install.XXXXXX")")"
trap 'rm -rf "$dir"' EXIT

# Makes a stand-in app at $1 whose executable prints the version $2.
make_app() {
  mkdir -p "$1/Contents/MacOS"
  printf '#!/bin/sh\necho %s\n' "$2" > "$1/Contents/MacOS/upaa"
  chmod +x "$1/Contents/MacOS/upaa"
}
make_app "$dir/unpacked/upaa.app" 0.14.0
mkdir "$dir/release"
(cd "$dir/unpacked" && zip -qr "$dir/release/upaa-macos-arm64.zip" upaa.app)
(cd "$dir/release" && shasum -a 256 upaa-macos-arm64.zip > SHA256SUMS)
# mv, which is what puts the app in place. The first time, the other install's app gets there just before.
mkdir "$dir/bin"
cat > "$dir/bin/mv" << EOF
#!/bin/sh
if [ -d "$dir/other" ]; then /bin/mv "$dir/other/upaa.app" "$dir/Apps/upaa.app" && rmdir "$dir/other"; fi
exec /bin/mv "\$@"
EOF
chmod +x "$dir/bin/mv"

for at_once in no yes; do
  rm -rf "$dir/Apps"
  make_app "$dir/Apps/upaa.app" 0.13.0
  [ "$at_once" = no ] || make_app "$dir/other/upaa.app" 0.14.0
  PATH="$dir/bin:$PATH" UPAA_DOWNLOAD_BASE="file://$dir/release" UPAA_APP_DIR="$dir/Apps" UPAA_BIN_DIR="$dir/commands" \
    sh install.sh > "$dir/output" 2>&1 || { echo "install.sh failed (another at once: $at_once):" >&2; cat "$dir/output" >&2; exit 1; }
  got="$("$dir/Apps/upaa.app/Contents/MacOS/upaa")"
  [ "$got" = 0.14.0 ] || { echo "installed $got, not 0.14.0 (another at once: $at_once)" >&2; exit 1; }
  got="$(ls "$dir/Apps/upaa.app")"
  [ "$got" = Contents ] || { echo "the app has more in it than its Contents (another at once: $at_once): $got" >&2; exit 1; }
  [ "$(readlink "$dir/commands/upaa")" = "$dir/Apps/upaa.app/Contents/Resources/bin/upaa" ] || { echo "no upaa command" >&2; exit 1; }
done

echo "install.sh: passed"
