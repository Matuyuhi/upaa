# Marks the prompt for the terminal with OSC 133: A where the prompt starts, B where the typed command starts,
# C where the command's output starts. With the marks, libghostty-vt clears the prompt when the width changes instead
# of rewrapping it, so zsh redraws it in place (issue #59). libghostty-vt's C API assumes by default that the shell
# does not redraw, so A says redraw=1. The marks go inside PS1, so zsh writes them again each time it redraws the
# prompt.
#
# Also tells upaa what was typed for each command as it starts, its exit code as it ends, and the shell's jobs, with its
# own OSC 7385 and the key that upaa gave this shell, so that only this shell's reports count
# (core/src/term/ShellCommand.zig).

_upaa_precmd() {
  local code=$?
  builtin emulate -L zsh
  builtin print -rn -- $'\e]7385;end='"$_upaa_key;$code"$'\a'
  # Tells upaa the processes of the shell's jobs, in the background or stopped, so it asks before closing the pane
  # would end them, and stops asking when they end before the next prompt (#129). A job disowned with &! or disown, as
  # themes start their daemons (powerlevel10k's gitstatusd), is not one. Each value of jobstates is the job's state,
  # its mark, then pid=state for each of its processes.
  local -a pids=(${${(M)${(s.:.)${(j.:.)jobstates}}:#<->=*}%%=*})
  builtin print -n "\e]7385;jobs=$_upaa_key;${(j:,:)pids}\a"
  # A program that was killed, or whose ssh lost its connection, leaves the terminal as it was using it. So before the
  # prompt this turns off the keys of the Kitty protocol, which the shell cannot read (CSI < u, for each screen, as each has
  # its own), has the whole screen scroll (CSI r), goes back from the alternate screen (1049), shows the cursor (25) (#637),
  # and turns off the reports of the mouse and of the focus, which would arrive as text (#634). CSI r and 1049 move the
  # cursor, and 1049 puts it back where ESC 7 saved it on the screen it goes back to. Not while a job is stopped, which may
  # count on all this once it goes on. fish/vendor_conf.d/upaa.fish has the same.
  [[ -n ${(M)${(v)jobstates}:#suspended*} ]] ||
    builtin print -n '\e[<99u\e7\e[r\e[?1049l\e[?25h\e[<99u\e[?9;1000;1002;1003;1004;1005;1006;1015;1016l'
  # Themes such as powerlevel10k set PS1 in their own precmd hook, so this one moves itself to the end. Hooks after
  # it may still replace PS1 for this prompt, so this prompt's start is marked directly.
  if [[ ${precmd_functions[-1]} != _upaa_precmd ]]; then
    precmd_functions=(${precmd_functions:#_upaa_precmd} _upaa_precmd)
    builtin print -n '\e]133;A;redraw=1\a'
    return
  fi
  # Mark PS1 as it is now: the unmarked one from last time, or what a theme just set.
  [[ $PS1 != "$_upaa_marked_ps1" ]] || PS1=$_upaa_ps1
  typeset -g _upaa_ps1=$PS1
  PS1=$'%{\e]133;A;redraw=1\a%}'$PS1$'%{\e]133;B\a%}'
  typeset -g _upaa_marked_ps1=$PS1
}

_upaa_preexec() {
  builtin emulate -L zsh
  # The list of jobs no longer holds once the command runs: it may replace the shell (exec bash, which keeps its
  # pid), and the shell after it may not report. -1 has upaa look at the terminal's processes until the next prompt
  # (#94).
  builtin print -n "\e]7385;jobs=$_upaa_key;-1\a"
  # The agent that an ssh started here asks for keys, for the warning about a key on a short curve (#806).
  builtin print -rn -- $'\e]7385;agent='"$_upaa_key;${SSH_AUTH_SOCK//[[:cntrl:]]/ }"$'\a'
  # On one line, and only its start, as much as upaa keeps (typed_max there). $1 is empty while zsh keeps no
  # history.
  local typed=${${1:-$2}[1,256]}
  builtin print -rn -- $'\e]7385;run='"$_upaa_key;${typed//[[:cntrl:]]/ }"$'\a'
  # Other preexec hooks and the command see PS1 without the marks.
  [[ $PS1 != "$_upaa_marked_ps1" ]] || PS1=$_upaa_ps1
  builtin print -n '\e]133;C\a'
}

builtin zmodload zsh/parameter
typeset -ga precmd_functions preexec_functions
precmd_functions+=(_upaa_precmd)
preexec_functions+=(_upaa_preexec)

# claude loads upaa's Claude Code plugin, which tells it about the upaa command, when the app gives its folder (#255).
# And an ssh that it runs asks for a passphrase in upaa, not in the terminal, where the question would land on Claude Code's
# screen and share its keys (#540): ssh starts the program in SSH_ASKPASS for it. Not when the user has set that up in a way
# of their own. git gets no question of its own into the terminal either, which it would ask when ssh's way fails for it.
# The user's own claude wins: a function from their .zshenv, read before this file, or a function or alias from their
# .zshrc, read after it. The function keyword keeps an alias of that name from being expanded here.
if [[ -d $UPAA_CLAUDE_PLUGIN || -x $UPAA_ASKPASS ]] && (( ! ${+functions[claude]} )); then
  function claude {
    local -a args
    if [[ -d $UPAA_CLAUDE_PLUGIN ]]; then
      args=(--plugin-dir "$UPAA_CLAUDE_PLUGIN")
      # upaa sends a step of the wheel for each row, and Claude Code goes further than that the faster they come,
      # except in the terminals it knows (#568). So this is off, unless the user's settings say. A --settings of their
      # own comes after this one and replaces it.
      command grep -qs wheelScrollAccelerationEnabled "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/settings.json" ||
        args+=(--settings '{"wheelScrollAccelerationEnabled":false}')
    fi
    if [[ -x $UPAA_ASKPASS ]] && (( ! ${+SSH_ASKPASS} && ! ${+SSH_ASKPASS_REQUIRE} )); then
      local -x SSH_ASKPASS=$UPAA_ASKPASS SSH_ASKPASS_REQUIRE=force GIT_TERMINAL_PROMPT=${GIT_TERMINAL_PROMPT-0}
    fi
    command claude "${args[@]}" "$@"
  }
fi
