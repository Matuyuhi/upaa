# upaa puts its directory first in XDG_DATA_DIRS, so fish loads this file before the user's own config, as in Ghostty's
# fish integration. It puts XDG_DATA_DIRS back, and in an interactive shell marks the prompt for the terminal with
# OSC 133: A where the prompt starts, also when fish draws it again after Ctrl-C or an error, C where the command's
# output starts. With the marks, libghostty-vt clears the prompt when the width changes instead of rewrapping it, so
# fish redraws it in place (issue #69). fish 4 marks the prompt itself, but A also has to say redraw=1 for the C API,
# as for zsh.

if set -q UPAA_XDG_DATA_DIRS
    set -gx XDG_DATA_DIRS $UPAA_XDG_DATA_DIRS
    set -e UPAA_XDG_DATA_DIRS
else
    set -e XDG_DATA_DIRS
end

# The key that upaa gave this shell for the reports below, with its own OSC 7385, so that only this shell's count
# (core/src/term/ShellCommand.zig). It goes no further than this shell.
set -g __upaa_key $UPAA_REPORT_KEY
set -e UPAA_REPORT_KEY

status is-interactive; or exit

function __upaa_prompt --on-event fish_prompt --on-event fish_cancel --on-event fish_posterror
    # Tells upaa the processes of the shell's jobs, running or stopped (#62), so it asks before closing the pane
    # would end them, and stops asking when they end before the next prompt (#129). A job disowned with disown is not
    # one.
    set -g __upaa_jobs (jobs --pid 2>/dev/null)
    set -l pids (string join , $__upaa_jobs)
    printf '\e]7385;jobs=%s;%s\a\e]133;A;redraw=1\a' "$__upaa_key" "$pids"
end

# The list of jobs no longer holds once a command runs: it may replace fish (exec bash, which keeps its pid), and the
# shell after it may not report. -1 has upaa look at the terminal's processes until the next prompt (#94).
function __upaa_output --on-event fish_preexec
    # What was typed goes too: on one line, and only its start, as much as upaa keeps (typed_max in ShellCommand.zig).
    set -l typed (string replace -ar '[[:cntrl:]]' ' ' -- (string sub -l 256 -- "$argv[1]"))
    printf '\e]7385;jobs=%s;-1\a\e]7385;run=%s;%s\a\e]133;C\a' "$__upaa_key" "$__upaa_key" "$typed"
end

# And the command's exit code as it ends. One that leaves a new job, stopped or in the background, has not ended, and
# $status is still that of the command before it; after fg it is 0, whether the job failed or stopped again. For these
# upaa gets 146, zsh's code for a stopped one (stopped in ShellCommand.zig), which gives no result.
function __upaa_ended --on-event fish_postexec
    set -l code $status
    set -l job (jobs --last --pid 2>/dev/null)
    if set -q job[1]; and not contains -- $job[1] $__upaa_jobs; or string match -qr '^\s*fg\b' -- "$argv[1]"
        set code 146
    end
    printf '\e]7385;end=%s;%s\a' "$__upaa_key" $code
    # A program that was killed, or whose ssh lost its connection, leaves the terminal as it was using it. So this goes
    # back from the alternate screen (1049; saving the cursor first keeps it in place when already back), shows the cursor
    # (25), turns off the keys of the Kitty protocol (CSI < u; fish 4 turns its own on again) (#637), and the reports of the
    # mouse and of the focus, which would arrive as text at the prompt (#634). Not while a job is stopped, which may count
    # on them once it goes on. zsh/upaa-integration.zsh has the same.
    set -l pids (jobs --pid 2>/dev/null)
    set -l states (set -q pids[1]; and command ps -o state= -p (string join , $pids))
    string match -q 'T*' '' $states; or printf '\e7\e[?1049l\e[?25h\e[<99u\e[?9;1000;1002;1003;1004;1005;1006;1015;1016l'
end

# A line that fish cannot read runs nothing and leaves $status as it was. 127 is what fish -c gives for one.
function __upaa_unread --on-event fish_posterror
    printf '\e]7385;run=%s;\a\e]7385;end=%s;127\a' "$__upaa_key" "$__upaa_key"
end

# claude loads upaa's Claude Code plugin, which tells it about the upaa command, when the app gives its folder (#255), and
# an ssh that it runs asks for a passphrase in upaa, unless the user has set SSH_ASKPASS up in a way of their own (#540), as
# in zsh (zsh/upaa-integration.zsh). The user's own claude wins: one in their functions folder (functions -q loads it), or
# one their config.fish defines, which fish reads after this file.
if test -d "$UPAA_CLAUDE_PLUGIN" -o -x "$UPAA_ASKPASS"; and not functions -q claude
    function claude
        set -l args
        if test -d "$UPAA_CLAUDE_PLUGIN"
            set args --plugin-dir "$UPAA_CLAUDE_PLUGIN"
            # upaa sends a step of the wheel for each row, and Claude Code goes further than that the faster they come,
            # except in the terminals it knows (#568). So this is off, unless the user's settings say. A --settings of their
            # own comes after this one and replaces it.
            set -l folder $CLAUDE_CONFIG_DIR
            test -n "$folder"; or set folder ~/.claude
            command grep -qs wheelScrollAccelerationEnabled "$folder/settings.json"
            or set -a args --settings '{"wheelScrollAccelerationEnabled":false}'
        end
        if test -x "$UPAA_ASKPASS"; and not set -q SSH_ASKPASS; and not set -q SSH_ASKPASS_REQUIRE
            set -fx SSH_ASKPASS "$UPAA_ASKPASS"
            set -fx SSH_ASKPASS_REQUIRE force
            set -q GIT_TERMINAL_PROMPT; or set -fx GIT_TERMINAL_PROMPT 0
        end
        command claude $args $argv
    end
end
