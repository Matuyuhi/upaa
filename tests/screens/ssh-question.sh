#!/bin/bash
# What an ssh asks while Claude Code runs shows in a box over the pane (#540), off Claude Code's input: typing goes on into
# Claude Code until the field is clicked, the passphrase typed there reaches that ssh and is found nowhere after it, a
# wrong one is asked for again and the next goes into the field without a click, and Cancel makes ssh fail.
# Another program that starts upaa-askpass, or is only named ssh, gets no box. Claude Code is a stand-in that keeps what is
# typed into it and runs what this script tells it to on its own terminal, as Claude Code's plugins do; ssh is the real one,
# with a key and a server made for this. Also takes the picture of the box.
# Run by the unit job of .github/workflows/test.yml from the repository's root, after the build, with the folder for
# its pictures.
set -euo pipefail
. "$(dirname "$0")/keys.sh"

pictures="$PWD/$1"
here="$PWD/$(dirname "$0")"
domain=com.matuyuhi.upaa
port=2540
secret='open sesame'
# In the picture, so the same on every run.
work=/private/tmp/upaa-ssh
login="$(dscl . -read "/Users/$USER" UserShell | awk '{print $2}')"
pid= server=
dark_mode='tell appearance preferences to set dark mode to'
clean() {
  for process_id in $pid $server; do kill "$process_id" 2>/dev/null || true; done
  sudo dscl . -create "/Users/$USER" UserShell "$login"
  defaults delete "$domain" 2>/dev/null || true
  events "$dark_mode false" || true
  rm -rf "$work"
}
trap clean EXIT

# For the picture.
events "$dark_mode true"
mkdir -p "$work/config/upaa" "$work/bin" "$work/claude" "$work/zsh"
chmod 700 "$work"
printf '%s\n' 'mascot = false' 'notifications = false' > "$work/config/upaa/config"
echo 'precmd() { eval "$PROMPT_COMMAND"; }' > "$work/zsh/.zshrc"
ssh-keygen -q -t ed25519 -N "$secret" -C test -f "$work/id_test"
ssh-keygen -q -t ed25519 -N '' -C test -f "$work/host"
printf '%s\n' "Port $port" 'ListenAddress 127.0.0.1' "HostKey $work/host" "AuthorizedKeysFile $work/id_test.pub" \
  'StrictModes no' 'PidFile none' 'UsePAM no' > "$work/server"
printf '%s\n' 'Host known' 'HostKeyAlias known' 'Host new' 'HostKeyAlias new' 'Host *' 'HostName 127.0.0.1' "Port $port" \
  "IdentityFile $work/id_test" 'IdentitiesOnly yes' 'IdentityAgent none' "UserKnownHostsFile $work/hosts" > "$work/ssh_config"
echo "known $(cut -d' ' -f1,2 "$work/host.pub")" > "$work/hosts"
/usr/sbin/sshd -D -e -f "$work/server" 2> "$work/server.log" &
server=$!
# Runs each file do-1, do-2 and so on once it is there, and writes how it ended.
cat > "$work/bin/claude" <<SH
#!/bin/sh
clear
tty > "$work/tty"
stty -icanon -echo
printf '\\033[20;1H> \\033[?25l'
(
  n=1
  while :; do
    until [ -e "$work/do-\$n" ]; do sleep 0.1; done
    sh "$work/do-\$n" > "$work/out-\$n" 2>&1
    echo "\$?" > "$work/code-\$n"
    n=\$((n + 1))
  done
) &
tee "$work/typed"
SH
chmod +x "$work/bin/claude"
# A program with only the name of ssh.
cp /bin/bash "$work/bin/ssh"
codesign --force --sign - "$work/bin/ssh" 2>/dev/null

box() { place AXStaticText value "$1" > /dev/null; }
no_box() { absent place AXButton name Cancel > /dev/null; }
field() { at="$(place AXTextField description "Key passphrase: $work/id_test")"; }
button() { at="$(place AXButton name "$1")"; }
click() { swift "$here/pointer.swift" $at click; }
typed() { [ "$(cat "$work/typed" 2>/dev/null)" = "$1" ]; }
stop() { echo "wrong: $1"; tail "$work"/out-* "$work"/code-* "$work/server.log" 2>/dev/null || true; screencapture -x "$pictures/ssh-failed.png"; exit 1; }
n=0
# Has the stand-in run a line.
run() { n=$((n + 1)); echo "$1" > "$work/do.new"; mv "$work/do.new" "$work/do-$n"; }
# Whether it has ended, with success or not.
ssh_ended() {
  [ -s "$work/code-$n" ] || return 1
  local as=badly
  [ "$(cat "$work/code-$n")" != 0 ] || as=well
  [ "$as" = "$1" ]
}

sudo dscl . -create "/Users/$USER" UserShell /bin/zsh
defaults delete "$domain" 2>/dev/null || true
follow_shells
UPAA_NO_UPDATE_CHECK=1 XDG_CONFIG_HOME="$work/config" CLAUDE_CONFIG_DIR="$work/claude" ZDOTDIR="$work/zsh" \
  build/upaa.app/Contents/MacOS/upaa -AppleLanguages '(en)' -ApplePersistenceIgnoreState YES 2> "$work/app.log" &
pid=$!
process="(first process whose unix id is $pid)"
reached has_window || stop 'upaa showed no window'
reached prompted 1 || stop 'the shell showed no prompt'
type_line "cd $work && PATH=$work/bin:\$PATH && claude"
reached test -e "$work/typed" || stop 'the stand-in did not start'

ssh="/usr/bin/ssh -F $work/ssh_config"
run "$ssh known true"
reached field || stop 'no box for the passphrase'
events 'keystroke "hello"'
reached typed hello || stop "Claude Code got: $(cat -v "$work/typed")"
shoot "$pictures/ssh-question.png" 1 -x -o -l "$(swift tests/screens/window.swift "$pid")"
field && click
events 'keystroke "wrong"' && events 'key code 36'
reached box 'That was not accepted. Try again.' || stop 'the box does not say that the passphrase was wrong'
events "keystroke \"$secret\"" && events 'key code 36'
reached ssh_ended well || stop 'ssh did not get the passphrase'
reached no_box || stop 'the box stayed after the answer'
events 'keystroke " again"'
reached typed 'hello again' || stop "after the answer Claude Code got: $(cat -v "$work/typed")"

run "$ssh new true"
reached box 'First connection to new' || stop 'no box for a new host'
box "$(ssh-keygen -lf "$work/host.pub" | awk '{print $2}')" || stop "the box does not show the host's fingerprint"
# Claude Code's input goes to the top, as after its screen is cleared, and the box to the bottom.
button Connect
top="${at#* }"
printf '\033[3;1H' > "$(cat "$work/tty")"
lower() { button Connect && [ "${at#* }" -gt "$top" ]; }
reached lower || stop "the box stayed over Claude Code's input"
button Connect && click
reached field || stop 'no box for the passphrase after the new host'
# The server takes a password too, which ssh would ask for next.
button Cancel && click
reached ssh_ended badly || stop 'ssh went on after Cancel'
reached no_box || stop 'the box stayed after Cancel'

# The words alone, upaa-askpass started by something else, and by a program named ssh. Each has ended by the time the box
# would show.
run "echo \"Enter passphrase for key 'a': \" > /dev/tty; \"\$SSH_ASKPASS\" \"Enter passphrase for key 'a': \""
reached ssh_ended badly || stop 'upaa-askpass did not refuse a shell'
run "ssh -c '\"\$SSH_ASKPASS\" \"Enter passphrase for key: \"; exit \$?'"
reached ssh_ended badly || stop 'upaa-askpass did not refuse a program named ssh'
reached no_box || stop 'a box for a question that no ssh asks'
[ -z "$(cat "$work/out-3" "$work/out-4")" ] || stop 'an answer to a question that no ssh asks'

# In no file that upaa, the stand-in or ssh wrote, no process's words or environment, and none of upaa's settings.
if grep -rlF "$secret" "$work" "$HOME/Library/Caches/$domain" 2>/dev/null; then stop 'the passphrase is in a file'; fi
if ps -Axeww -o command= | grep -vF 'grep -' | grep -F "$secret"; then stop 'the passphrase is in a process'; fi
if defaults read "$domain" 2>/dev/null | grep -F "$secret"; then stop 'the passphrase is in the settings'; fi
echo 'ok: the box asked, and only ssh got the answer'
