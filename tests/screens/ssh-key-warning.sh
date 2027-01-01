#!/bin/bash
# An ssh that is set up to log in with an old key gets a line under its command, before it prints anything (#806): with the
# keys' names, once a day for each destination, and not when a key of another kind could be used too or the setting is off. What
# runs on the far side then, such as a long line changed at its start and vim, draws as it would without the line. ssh is
# macOS's own, with keys and a server made for this. Also takes the picture of the line.
# Run by the unit job of .github/workflows/test.yml from the repository's root, after the build, with the folder for
# its pictures.
set -euo pipefail
. "$(dirname "$0")/keys.sh"

pictures="$PWD/$1"
domain=com.matuyuhi.upaa
port=2541
# In the picture, so the same on every run.
work=/private/tmp/upaa-key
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

events "$dark_mode true"
mkdir -p "$work/config/upaa" "$work/zsh" "$work/far"
chmod 700 "$work"
printf '%s\n' 'mascot = false' 'notifications = false' > "$work/config/upaa/config"
printf '%s\n' "PS1='~ %% '" 'precmd() { eval "$PROMPT_COMMAND"; }' > "$work/zsh/.zshrc"
ssh-keygen -q -t ed25519 -N '' -C test -f "$work/id_ed25519"
ssh-keygen -q -t ecdsa -b 256 -N '' -C test -f "$work/id_p256"
ssh-keygen -q -t ecdsa -b 384 -N '' -C test -f "$work/id_p384"
ssh-keygen -q -t ed25519 -N '' -C test -f "$work/host"
cat "$work"/id_*.pub > "$work/keys"
# The far side's shell, and what it writes once it takes what is typed.
cat > "$work/far/.zshrc" <<ZSH
PS1='deploy@prod:~\$ '
precmd() { echo >> "$work/far-prompts"; }
ZSH
printf '%s\n' "Port $port" 'ListenAddress 127.0.0.1' "HostKey $work/host" "AuthorizedKeysFile $work/keys" \
  'StrictModes no' 'PidFile none' 'UsePAM no' "SetEnv ZDOTDIR=$work/far" > "$work/server"
printf '%s\n' 'Host prod' "IdentityFile $work/id_ed25519" 'Host two' "IdentityFile $work/id_ed25519" "IdentityFile $work/id_p256" \
  'Host mixed' "IdentityFile $work/id_ed25519" "IdentityFile $work/id_p384" \
  'Host *' 'HostName 127.0.0.1' "Port $port" 'HostKeyAlias known' "UserKnownHostsFile $work/hosts" > "$work/ssh_config"
echo "known $(cut -d' ' -f1,2 "$work/host.pub")" > "$work/hosts"
/usr/sbin/sshd -D -e -f "$work/server" 2> "$work/server.log" &
server=$!
# So that the picture shows a command as it is typed every day.
echo "alias ssh='ssh -F $work/ssh_config'" >> "$work/zsh/.zshrc"

stop() { echo "wrong: $1"; screen || true; cat "$work/server.log"; screencapture -x "$pictures/ssh-key-failed.png"; exit 1; }
# What the pane shows, without its empty end.
screen() {
  press 'keystroke "a" using command down' 'keystroke "c" using command down' > /dev/null && sleep 0.3 && pbpaste | sed -e 's/ *$//'
}
# Whether there is no line, on a pane that could be read.
no_line() { reached shows 'deploy@prod:~$' || stop 'the pane could not be read'; ! grep -qF '⚠' "$work/screen"; }
shows() { screen > "$work/screen"; grep -qF "$1" "$work/screen"; }
far_prompted() { [ -e "$work/far-prompts" ] && [ "$(wc -l < "$work/far-prompts")" -ge "$1" ]; }

sudo dscl . -create "/Users/$USER" UserShell /bin/zsh
defaults delete "$domain" 2>/dev/null || true
follow_shells
# No agent, and the Japanese words, as the design has them.
SSH_AUTH_SOCK= UPAA_NO_UPDATE_CHECK=1 XDG_CONFIG_HOME="$work/config" ZDOTDIR="$work/zsh" \
  build/upaa.app/Contents/MacOS/upaa -AppleLanguages '(ja)' -ApplePersistenceIgnoreState YES 2> "$work/app.log" &
pid=$!
process="(first process whose unix id is $pid)"
reached has_window || stop 'upaa showed no window'
reached prompted 1 || stop 'the shell showed no prompt'

line='⚠ ed25519 の鍵を使う設定です。P-384 がおすすめです'
type_line 'ssh prod'
reached far_prompted 1 || stop 'ssh did not log in'
shoot "$pictures/ssh-key-warning.png" 1 -x -o -l "$(swift tests/screens/window.swift "$pid")"
reached shows "$line" || stop 'no line about the key'
[ "$(grep -nF "$line" "$work/screen" | cut -d: -f1)" = 2 ] || stop 'the line is not right under the command'

# A line that wraps, changed at its start, then vim and back.
long="$(printf 'a%.0s' $(seq 150))"
press "keystroke \"echo $long\"" 'keystroke "a" using control down' 'keystroke "X=1 "'
events 'key code 36'
reached far_prompted 2 || stop 'the far side did not take a long line'
type_line "vim -u NONE -N $work/note"
reached test -e "$work/.note.swp" || stop 'vim did not open the file'
press 'keystroke "ione"' 'key code 53' 'keystroke ":wq"'
events 'key code 36'
reached far_prompted 3 || stop 'vim did not end'
[ "$(cat "$work/note")" = one ] || stop 'vim did not get what was typed'
shows "deploy@prod:~\$ X=1 echo $long" || stop 'the long line is broken'
[ "$(grep -cF "$line" "$work/screen")" = 1 ] || stop 'the line is not there once'
# Ends that ssh, and starts the next on a clear screen, right after another command.
prompts=1
next() {
  type_line exit
  prompts=$((prompts + 1))
  reached prompted "$prompts" || stop 'ssh did not end'
  rm "$work/far-prompts"
  press "keystroke \"clear$2\"" "keystroke \"ssh $1\"" 'key code 36'
  reached far_prompted 1 || stop "ssh $1 did not log in"
}
next prod ' && '
no_line || stop 'the line came twice on one day'
# The others are the same destination to upaa, so what it keeps of today is taken away.
defaults delete "$domain" ssh-key-warned
# As two commands, which are both looked at while the ssh starts.
next two '" & return & "'
prompts=$((prompts + 1)) # Its `clear` was a command of its own, with a prompt after it.
reached shows '⚠ ed25519 と P-256 の鍵を使う設定です。P-384 がおすすめです' || stop 'no line about two kinds of old keys'
[ "$(grep -c '⚠' "$work/screen")" = 1 ] || stop 'the line is there twice'
defaults delete "$domain" ssh-key-warned
# The line also comes after `clear &&`, which the ones below without a line are typed after.
next prod ' && '
reached shows "$line" || stop 'no line after another command on the same line'
defaults delete "$domain" ssh-key-warned
next mixed ' && '
no_line || stop 'a line though a P-384 key may be used'
# The ssh that got the line first, which nothing is kept of now, once the setting is turned off in the open upaa. Remote control
# is turned on with it, as its socket shows that upaa has read the file.
printf '%s\n' 'ssh-key-warning = false' 'remote-control = true' >> "$work/config/upaa/config"
reached test -S "${TMPDIR%/}/upaa-$pid.sock" || stop 'upaa did not read the changed config'
next prod ' && '
no_line || stop 'a line with the setting off'
echo 'ok: the line came under ssh once, only for old keys, and not with the setting off'
