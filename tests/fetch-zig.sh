#!/bin/sh
# scripts/fetch-zig.sh with stand-ins for curl and minisign: that a download cut by its time goes on from where it stopped,
# and that one that never ends, or fails in another way, fails and leaves the Zig that is there.
# Run by scripts/test.sh from the repository's root.
set -eu

dir="$(realpath "$(mktemp -d "${TMPDIR:-/tmp}/upaa-fetch-zig.XXXXXX")")"
trap 'rm -rf "$dir"' EXIT
mkdir -p "$dir/scripts" "$dir/bin" "$dir/zig"
cp scripts/fetch-zig.sh "$dir/scripts"
version="$(sed -n 's/^VERSION=//p' scripts/fetch-zig.sh)"
tries="$(sed -n 's/^TRIES=//p' scripts/fetch-zig.sh)"

printf '#!/bin/sh\necho %s\n' "$version" > "$dir/zig/zig"
chmod +x "$dir/zig/zig"
tar -cJf "$dir/whole" -C "$dir" zig
# Gives 100 bytes of the file, so it needs several calls, and says that its time was up until the output is whole. They are
# the next 100 with -C, and the first without. Without --max-time it fails, as it would never end. With $FAILS it fails with
# that code instead.
cat > "$dir/bin/curl" << EOF
#!/bin/sh
echo call >> "$dir/calls"
[ -z "\$FAILS" ] || exit "\$FAILS"
timed= goes_on=
while [ "\$1" != -o ]; do
  case "\$1" in --max-time) timed=yes ;; -C) goes_on=yes ;; esac
  shift
done
[ -n "\$timed" ] || exit 1
[ -n "\$goes_on" ] || rm -f "\$2"
case "\$2" in *.minisig) echo signature > "\$2"; exit ;; esac
size="\$(cat "\$2" 2> /dev/null | wc -c)"
tail -c "+\$((size + 1))" "$dir/whole" | head -c 100 >> "\$2"
cmp -s "$dir/whole" "\$2" || exit 28
EOF
# The signature is right when the file is whole.
printf '#!/bin/sh\nfor file; do :; done\ncmp "%s" "$file"\n' "$dir/whole" > "$dir/bin/minisign"
chmod +x "$dir/bin/curl" "$dir/bin/minisign"

# Runs it with curl failing with the code $1, and checks its own exit code $2 and how often it called curl, $3.
check() {
  rm -f "$dir/calls"
  code=0
  FAILS="$1" PATH="$dir/bin:$PATH" sh "$dir/scripts/fetch-zig.sh" > "$dir/output" 2>&1 || code=$?
  calls="$(wc -l < "$dir/calls" | tr -d ' ')"
  [ "$code" = "$2" ] && [ "$calls" = "$3" ] ||
    { echo "curl failing with '$1': exit code $code after $calls calls, expected $2 after $3" >&2; cat "$dir/output" >&2; exit 1; }
}
size="$(wc -c < "$dir/whole")"
check "" 0 $(((size + 99) / 100 + 1))
[ "$("$dir/vendor/zig/zig")" = "$version" ] || { echo "vendor/zig is not the downloaded Zig" >&2; exit 1; }
touch "$dir/vendor/zig/before"
check 28 28 "$tries"
check 22 22 1
[ -e "$dir/vendor/zig/before" ] || { echo "a failed download took the Zig away that was there" >&2; exit 1; }

echo "fetch-zig.sh: passed"
