#!/usr/bin/env bash
# tmux-code-spawn entry point, called from the key bindings and hooks.
#
#   cs.sh key <kind> <client>                  spawn <kind>, or its list from inside its own popup
#                                              (claude-dir: a claude keyed on the directory, not the repo)
#   cs.sh list <kind> <client>                 open the <kind> list
#   cs.sh size bigger|smaller <client>         cycle the current popup kind's size and reopen it
#   cs.sh window next|previous <client>        close the popup and move the outer client's window
#   cs.sh escape <client> <session> <last>     client-session-changed hook
#   cs.sh bell <session>                       alert-bell hook
set -uo pipefail
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=helpers.sh
. "$DIR/helpers.sh"

# target <client>
# The client to act on: <client> itself, or the outer client once its popup is closed.
target() {
  local session outer
  session="$(client_session "$1")"
  [ -z "$(popup_kind "$session")" ] && {
    printf '%s' "$1"
    return
  }
  outer="$(outer_client "$session" "$1")"
  [ -n "$outer" ] && close_popup "$1" && printf '%s' "$outer"
}

list() {
  local sel session
  sel="$(mktemp)"
  popup "$2" "$1" "$(get_tmux_option "@cs_$1_list_title" " $1 ")" "$DIR/picker.sh $1 '$2' '$sel'"
  session="$(cat "$sel")"
  rm -f "$sel"
  [ -n "$session" ] && open_popup "$2" "$session"
}

spawn() {
  local path session cmd args
  path="$(tmux display-message -p -c "$2" '#{pane_current_path}')"
  case "$1" in
  claude | claude-dir)
    [ "$1" = claude ] && path="$(git -C "$path" rev-parse --show-toplevel 2>/dev/null || printf '%s' "$path")"
    session="cs-claude-$(session_hash "$path")"
    cmd="$(get_tmux_option @cs_claude_command 'claude')"
    args="$(get_tmux_option @cs_claude_args '')"
    ensure_session "$session" "$path" "$cmd${args:+ $args}" || return
    ;;
  float)
    session="cs-float-$(client_session "$2")"
    ensure_session "$session" "$path" || return
    ;;
  *)
    list "$1" "$2"
    return
    ;;
  esac
  # The window it was spawned from: the picker jumps back there, and bells are forwarded to it.
  tmux set-option -t "=$session:" @cs_origin "$(tmux display-message -p -c "$2" '#{window_id}')"
  open_popup "$2" "$session"
}

case "${1:-}" in
key)
  same=0
  [ "$(popup_kind "$(client_session "$3")")" = "$2" ] && same=1
  client="$(target "$3")"
  [ -n "$client" ] || exit 0
  if [ "$same" = 1 ]; then
    list "$2" "$client"
  else
    spawn "$2" "$client"
  fi
  ;;
list)
  client="$(target "$3")"
  [ -n "$client" ] && list "$2" "$client"
  ;;
size)
  session="$(client_session "$3")"
  kind="$(popup_kind "$session")"
  [ -n "$kind" ] || exit 0
  count=${#SIZES[@]}
  idx="$(get_tmux_option "@cs_${kind}_size_idx" 1)"
  [ "$2" = bigger ] && idx=$(((idx + 1) % count)) || idx=$(((idx - 1 + count) % count))
  tmux set-option -g "@cs_${kind}_size_idx" "$idx"
  client="$(target "$3")"
  [ -n "$client" ] && open_popup "$client" "$session"
  ;;
window)
  outer="$(outer_client "$(client_session "$3")" "$3")"
  [ -n "$outer" ] || exit 0
  tmux detach-client -t "$3"
  tmux "$2-window" -t "$(client_session "$outer")"
  ;;
escape)
  # A popup client switched to a regular session (e.g. from a session picker
  # inside it): close the popup and switch the outer client instead.
  [[ "${4:-}" == cs-* && "$3" != cs-* ]] || exit 0
  outer="$(outer_client "$4" "$2")"
  tmux detach-client -t "$2"
  [ -n "$outer" ] && tmux switch-client -c "$outer" -t "$3"
  ;;
bell)
  # A bell in a popup session rings its origin window's pane, so tmux's bell
  # machinery flags that window even though the session that rang is separate.
  [[ "$2" == cs-* ]] || exit 0
  origin="$(tmux show-option -qv -t "=$2:" @cs_origin 2>/dev/null)"
  [ -n "$origin" ] || exit 0
  [[ "$(tmux display-message -p -t "$origin" '#{session_name}' 2>/dev/null)" == cs-* ]] && exit 0
  tty="$(tmux display-message -p -t "$origin" '#{pane_tty}' 2>/dev/null)"
  [ -n "$tty" ] && printf '\a' 2>/dev/null >"$tty"
  ;;
esac
exit 0
