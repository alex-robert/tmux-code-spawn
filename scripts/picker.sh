#!/usr/bin/env bash
# fzf picker over panes, one mode per kind.
#
#   picker.sh <mode> <client> <sel-file>   interactive. A pane in a popup session
#                                          writes that session to <sel-file> for
#                                          cs.sh to open; any other is focused on <client>
#   picker.sh --list <mode>                print the rows and refresh the cache
#   picker.sh --preview <pane>             capture <pane> without trailing blank lines,
#                                          which would leave fzf's `follow` on padding
#   picker.sh --copy <text>                copy <text> to the clipboard
#   picker.sh --kill <mode> <arg>          kill what a row stands for
#
# Rows: pane_id \t kill-arg \t location \t displayed columns...
set -uo pipefail
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=helpers.sh
. "$DIR/helpers.sh"

rows_claude() {
  "$DIR/agents.sh"
}

# Joined on tty: pane_current_command misses an nvim spawned from yazi.
rows_nvim() {
  awk -v OFS='\t' -v home="$HOME" '
    NR == FNR { if ($2 ~ /(^|\/)nvim$/) tty["/dev/" $1]; next }
    $1 in tty { sub("^" home, "~", $4); print $2, "", $3, $3, $4 }
  ' <(ps -axo tty=,args=) FS='\t' \
    <(tmux list-panes -a -F $'#{pane_tty}\t#{pane_id}\t#{session_name}:#{window_index}.#{pane_index}\t#{pane_current_path}')
}

rows_float() {
  tmux list-panes -a -f '#{&&:#{m:cs-float-*,#{session_name}},#{&&:#{window_active},#{pane_active}}}' \
    -F $'#{pane_id}\t#{session_name}\t#{session_name}:#{window_index}.#{pane_index}\t#{s/^cs-float-//:session_name}\t#{pane_current_path}' |
    awk -F'\t' -v OFS='\t' -v home="$HOME" '{ sub("^" home, "~", $5); print }'
}

case "${1:-}" in
--list)
  cache="${TMPDIR:-/tmp}/tmux-code-spawn-$(id -u)-$2.cache"
  "rows_$2" >"$cache.$$" 2>/dev/null
  mv -f "$cache.$$" "$cache" 2>/dev/null || rm -f "$cache.$$"
  cat "$cache" 2>/dev/null
  exit 0
  ;;
--preview)
  # A line holding only escape codes (from -e) is still blank.
  tmux capture-pane -ept "${2:-}" 2>/dev/null |
    awk -v esc="$(printf '\033')" '
      { line = $0; gsub(esc "\\[[0-9;]*m", "", line) }
      line ~ /^[[:space:]]*$/ { held = held $0 "\n"; next }
      { printf "%s", held; held = ""; print }
    '
  exit 0
  ;;
--copy)
  copy_to_clipboard "${2:-}" && tmux display-message "tmux-code-spawn: copied ${2:-}"
  exit 0
  ;;
--kill)
  # A popup session dies with its last pane, a loose pane keeps the shell that hosted Claude.
  [ -n "${3:-}" ] || exit 0
  [ "$2" = claude ] && kill "$3"
  [ "$2" = float ] && tmux kill-session -t "=$3"
  exit 0
  ;;
esac

mode="$1" client="$2" sel_file="$3"
for tool in fzf $([ "$mode" = claude ] && echo jq); do
  command -v "$tool" >/dev/null 2>&1 || {
    tmux display-message "tmux-code-spawn: $tool is required for the picker"
    exit 0
  }
done

self="$DIR/picker.sh"
export FZF_DEFAULT_OPTS='' CS_PICKER="$self" CS_MODE="$mode"

extra_opts=()
fzf_options="$(get_tmux_option @cs_fzf_options '')"
[ -n "$fzf_options" ] && eval "extra_opts=($fzf_options)"

# The first frame can come from the cache, then the real list replaces it. A
# cached frame can show a stale status, hence @cs_picker_cache.
cache="${TMPDIR:-/tmp}/tmux-code-spawn-$(id -u)-$mode.cache"
list_cmd=("$self" --list "$mode")
sync_opts=()
mtime=$(file_mtime "$cache")
if [ "$(get_tmux_option @cs_picker_cache 'on')" = on ] &&
  [ -s "$cache" ] && [ -n "$mtime" ] && [ $(($(date +%s) - mtime)) -lt 3600 ]; then
  list_cmd=(cat "$cache")
  sync_opts=(--bind "load:unbind(load)+reload-sync($self --list $mode)")
fi

header='enter: jump · ctrl-x: kill · ctrl-y: copy'
[ "$mode" = nvim ] && header='enter: jump · ctrl-y: copy'

# The reload after a kill waits a beat so the process is gone when the rows are listed.
sel=$("${list_cmd[@]}" | fzf --ansi --delimiter='\t' --with-nth=4.. \
  --reverse --cycle --header="$header" \
  --preview="$self --preview {1}" --preview-window='top,70%,follow' \
  --bind="ctrl-x:execute-silent($self --kill $mode {2})+reload(sleep 0.3; $self --list $mode)" \
  --bind="ctrl-y:execute-silent($self --copy {3})+abort" \
  --bind='change:first' \
  ${sync_opts[@]+"${sync_opts[@]}"} \
  ${extra_opts[@]+"${extra_opts[@]}"})

[ -n "$sel" ] || exit 0
pane="${sel%%$'\t'*}"
session="$(tmux display-message -p -t "$pane" '#{session_name}' 2>/dev/null)"

if [[ "$session" == cs-* ]]; then
  # Move the outer client to the window the session was spawned from, then let
  # cs.sh open the session in a popup over it.
  origin="$(tmux show-option -qv -t "=$session:" @cs_origin 2>/dev/null)"
  [ -n "$origin" ] && tmux switch-client -c "$client" -t "$origin" 2>/dev/null
  printf '%s' "$session" >"$sel_file"
else
  tmux switch-client -c "$client" -t "$session" 2>/dev/null
fi
tmux select-window -t "$pane" 2>/dev/null
tmux select-pane -t "$pane" 2>/dev/null
exit 0
