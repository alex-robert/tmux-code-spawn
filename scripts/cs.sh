#!/usr/bin/env bash
# tmux-code-spawn entry point, called from the key bindings.
#
#   cs.sh key <key> <client> <pane>    toggle the <key> pane (claude, claude-dir, float) for <pane>,
#                                      the client's current one: spawn, show, focus, jump to or hide it
#                                      (claude-dir: a claude keyed on the directory, not the repo)
#   cs.sh list <kind> <client> <pane>  open the <kind> list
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

# toggle_pane <kind> <id> <dir> <window> <client> <pane> [command]
# Hidden when it is <pane>, else spawned, shown, focused (select-pane also brings a float to
# the front) or jumped to.
toggle_pane() {
  local found
  found="$(find_cs_pane "$1" "$2")"
  [ -z "$found" ] && {
    spawn_float "$1" "$2" "$3" "$4" ${7:+"$7"}
    return
  }
  [ "$found" = "$6" ] && {
    park_float "$found"
    return
  }
  [ "$(tmux display-message -p -t "$found" '#{window_id}')" = "$4" ] && {
    tmux select-pane -t "$found"
    return
  }
  reveal "$found" "$5" "$4"
}

# toggle <key> <client> <pane>
toggle() {
  local kind="${1%-dir}" win session path id args cmd=''
  IFS=$'\t' read -r win session path < <(tmux display-message -p -t "$3" \
    $'#{window_id}\t#{session_name}\t#{pane_current_path}')
  case "$1" in
  claude | claude-dir)
    [ "$1" = claude ] && path="$(git -C "$path" rev-parse --show-toplevel 2>/dev/null || printf '%s' "$path")"
    id="$(session_hash "$path")"
    cmd="$(get_tmux_option @cs_claude_command 'claude')"
    args="$(get_tmux_option @cs_claude_args '')"
    cmd="$cmd${args:+ $args}"
    ;;
  float) id="$session" ;;
  *) return ;;
  esac
  cs_locked toggle_pane "$kind" "$id" "$path" "$win" "$2" "$3" "$cmd"
}

# list <kind> <client> <pane>
# The picker is a modal float over the shown panes (-K: even the prefix goes to fzf, -A: above
# a zoomed pane), and what it picks is stacked on top of them. A parked pane picked is shown
# in the window it was last shown in, or else the current one.
list() {
  local sel pane win session origin
  win="$(tmux display-message -p -t "$3" '#{window_id}')"
  sel="$(mktemp)"
  # shellcheck disable=SC2086 # deliberate split of the geometry args
  tmux new-pane -W -O -K -A -t "$win" $FLOAT_GEO -T "$(get_tmux_option "@cs_$1_list_title" " $1 ")" \
    "$DIR/picker.sh $1 '$2' '$sel'"
  pane="$(cat "$sel")"
  rm -f "$sel"
  [ -n "$pane" ] || return 0
  IFS=$'\t' read -r session origin < <(tmux display-message -p -t "$pane" $'#{session_name}\t#{@cs_origin}')
  [ "$session" = "$STORE" ] && [ -n "$origin" ] && tmux switch-client -c "$2" -t "$origin" 2>/dev/null && win="$origin"
  reveal "$pane" "$2" "$win"
}

case "${1:-}" in
key) toggle "$2" "$3" "$4" ;;
list) list "$2" "$3" "$4" ;;
park) park_cs "$2" ;;
esac
exit 0