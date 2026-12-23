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
    set -l pids (string join , (jobs --pid 2>/dev/null))
    printf '\e]7385;jobs=%s;%s\a\e]133;A;redraw=1\a' "$__upaa_key" "$pids"
end

# The list of jobs no longer holds once a command runs: it may replace fish (exec bash, which keeps its pid), and the
# shell after it may not report. -1 has upaa look at the terminal's processes until the next prompt (#94).
function __upaa_output --on-event fish_preexec
    # What was typed goes too: on one line, and only its start, as much as upaa keeps (typed_max in ShellCommand.zig).
    set -l typed (string replace -ar '[[:cntrl:]]' ' ' -- (string sub -l 256 -- "$argv[1]"))
    printf '\e]7385;jobs=%s;-1\a\e]7385;run=%s;%s\a\e]133;C\a' "$__upaa_key" "$__upaa_key" "$typed"
end

# And the command's exit code as it ends.
function __upaa_ended --on-event fish_postexec
    printf '\e]7385;end=%s;%s\a' "$__upaa_key" $status
end

# claude loads upaa's Claude Code plugin, which tells it about the upaa command, when the app gives its folder (#255), and
# an ssh that it runs asks for a passphrase in upaa, unless the user has set SSH_ASKPASS up in a way of their own (#540), as
# in zsh (zsh/upaa-integration.zsh). The user's own claude wins: one in their functions folder (functions -q loads it), or
# one their config.fish defines, which fish reads after this file.
if test -d "$UPAA_CLAUDE_PLUGIN" -o -x "$UPAA_ASKPASS"; and not functions -q claude
    function claude
        set -l plugin
        test -d "$UPAA_CLAUDE_PLUGIN"; and set plugin --plugin-dir "$UPAA_CLAUDE_PLUGIN"
        if test -x "$UPAA_ASKPASS"; and not set -q SSH_ASKPASS; and not set -q SSH_ASKPASS_REQUIRE
            set -fx SSH_ASKPASS "$UPAA_ASKPASS"
            set -fx SSH_ASKPASS_REQUIRE force
            set -q GIT_TERMINAL_PROMPT; or set -fx GIT_TERMINAL_PROMPT 0
        end
        command claude $plugin $argv
    end
end
