#!/usr/bin/env bash
# tmux-code-spawn entry point, called from the key bindings.
#
#   cs.sh key float <client> <pane>    toggle the float of <pane>'s session, <pane> being the
#                                      client's current one: spawn, show, focus, jump to or hide it
#   cs.sh key agent <client> <pane>    toggle the agent keyed on <pane>'s directory or repo, any
#                                      kind, else open the spawn chooser
#   cs.sh list <mode> <client> <pane>  open the <mode> picker (agent, float, nvim)
#   cs.sh park <pane>                  park <pane> if it is a code-spawn pane
#
# <pane> comes from the binding: `display-message -c <client>` expands pane formats against
# the latest session, not the client's.
set -uo pipefail
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=helpers.sh
. "$DIR/helpers.sh"

# park_cs <pane>
park_cs() {
  [ -n "$(tmux display-message -p -t "$1" '#{@cs_kind}')" ] && park_float "$1"
}

# reveal <pane> <client> <window>
# A parked <pane> is shown in <window>, a shown one is jumped to.
reveal() {
  if [ "$(tmux display-message -p -t "$1" '#{session_name}')" = "$STORE" ]; then
    show_float "$1" "$3"
    return
  fi
  tmux switch-client -c "$2" -t "$1" \; select-window -t "$1" \; select-pane -t "$1"
}

# focus_pane <found> <window> <client> <pane>
# Hidden when it is <pane>, else focused (select-pane also brings a float to the front) or jumped to.
focus_pane() {
  [ "$1" = "$4" ] && {
    park_float "$1"
    return
  }
  [ "$(tmux display-message -p -t "$1" '#{window_id}')" = "$2" ] && {
    tmux select-pane -t "$1"
    return
  }
  reveal "$1" "$3" "$2"
}

# toggle_pane <kind> <id> <dir> <window> <client> <pane> [command]
toggle_pane() {
  local found
  found="$(find_cs_pane "$1" "$2")"
  [ -n "$found" ] || {
    spawn_float "$1" "$2" "$3" "$4" ${7:+"$7"}
    return
  }
  focus_pane "$found" "$4" "$5" "$6"
}

# toggle_float <client> <pane>
toggle_float() {
  local win session path
  IFS=$'\t' read -r win session path < <(tmux display-message -p -t "$2" \
    $'#{window_id}\t#{session_name}\t#{pane_current_path}')
  cs_locked toggle_pane float "$session" "$path" "$win" "$1" "$2"
}

# repo_root <dir>
repo_root() {
  git -C "$1" rev-parse --show-toplevel 2>/dev/null || printf '%s' "$1"
}

# find_agent_pane <dir-id> <repo-id>
# An agent pane of any kind keyed on the directory, else on the repo.
# ponytail: several agents on the same key -> the first listed wins, the picker reaches the others.
find_agent_pane() {
  tmux list-panes -a -F $'#{pane_id}\t#{@cs_kind}\t#{@cs_id}' 2>/dev/null |
    awk -F'\t' -v d="$1" -v r="$2" '
      $2 == "" || $2 == "float" { next }
      $3 == d { print $1; done = 1; exit }
      $3 == r && alt == "" { alt = $1 }
      END { if (!done && alt != "") print alt }
    '
}

# toggle_agent <client> <pane>
# Returns 2 when there is no agent to toggle.
toggle_agent() {
  local win path kind found
  IFS=$'\t' read -r win path kind < <(tmux display-message -p -t "$2" \
    $'#{window_id}\t#{pane_current_path}\t#{@cs_kind}')
  found="$2"
  [ -z "$kind" ] || [ "$kind" = float ] &&
    found="$(find_agent_pane "$(session_hash "$path")" "$(session_hash "$(repo_root "$path")")")"
  [ -n "$found" ] || return 2
  focus_pane "$found" "$win" "$1" "$2"
}

# spawn_agent <agent> <repo|dir> <client> <pane>
# Toggles the <agent> keyed on <pane>'s repo or directory, spawning it from its options.
spawn_agent() {
  local win path cmd args
  IFS=$'\t' read -r win path < <(tmux display-message -p -t "$4" $'#{window_id}\t#{pane_current_path}')
  [ "$2" = repo ] && path="$(repo_root "$path")"
  cmd="$(get_tmux_option "@cs_$1_command" "$1")"
  args="$(get_tmux_option "@cs_$1_args" '')"
  cs_locked toggle_pane "$1" "$(session_hash "$path")" "$path" "$win" "$3" "$4" "$cmd${args:+ $args}"
}

# pick <window> <geometry> <title> <picker args...>
# Runs the picker in a modal float over the shown panes (-K: even the prefix goes to fzf, -A:
# above a zoomed pane) and prints what it selected.
pick() {
  local sel win="$1" geo="$2" title="$3"
  shift 3
  sel="$(mktemp)"
  # shellcheck disable=SC2086 # deliberate split of the geometry args
  tmux new-pane -W -O -K -A -t "$win" $geo -T "$title" "$DIR/picker.sh $* '$sel'"
  cat "$sel"
  rm -f "$sel"
}

# choose <client> <pane>
choose() {
  local sel
  sel="$(pick "$(tmux display-message -p -t "$2" '#{window_id}')" "$CHOOSE_GEO" ' spawn ' --choose)"
  [ -n "$sel" ] && picked "$sel" "$1" "$2"
}

# picked <selection> <client> <pane>
# A selection is either `+<agent> <repo|dir>` from the chooser, or a pane. A code-spawn pane picked
# is stacked on top of the shown ones; a parked one is shown in the window it was last shown in,
# or else the current one.
picked() {
  local win session origin
  [ "${1#+}" != "$1" ] && {
    # shellcheck disable=SC2086 # deliberate split into agent and keying
    spawn_agent ${1#+} "$2" "$3"
    return
  }
  win="$(tmux display-message -p -t "$3" '#{window_id}')"
  IFS=$'\t' read -r session origin < <(tmux display-message -p -t "$1" $'#{session_name}\t#{@cs_origin}')
  [ "$session" = "$STORE" ] && [ -n "$origin" ] && tmux switch-client -c "$2" -t "$origin" 2>/dev/null && win="$origin"
  reveal "$1" "$2" "$win"
}

# list <mode> <client> <pane>
list() {
  local sel
  sel="$(pick "$(tmux display-message -p -t "$3" '#{window_id}')" "$FLOAT_GEO" \
    "$(get_tmux_option "@cs_$1_list_title" " $1 ")" "$1" "'$2'")"
  [ -n "$sel" ] && picked "$sel" "$2" "$3"
}

case "${1:-}" in
key)
  [ "$2" = float ] && toggle_float "$3" "$4"
  [ "$2" = agent ] && {
    cs_locked toggle_agent "$3" "$4"
    [ $? -eq 2 ] && choose "$3" "$4"
  }
  ;;
list) list "$2" "$3" "$4" ;;
park) park_cs "$2" ;;
esac
exit 0