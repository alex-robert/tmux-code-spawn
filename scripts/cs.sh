#!/usr/bin/env bash
# tmux-code-spawn entry point, called from the key bindings.
#
#   cs.sh key float <client> <pane>    toggle the float of <pane>'s session, <pane> being the
#                                      client's current one: spawn, show, focus, jump to or hide it
#   cs.sh key agent <client> <pane>    toggle the agent keyed on <pane>'s working directory, any
#                                      kind, the last focused first, else open the spawn chooser
#   cs.sh spawn <client> <pane>        open the spawn chooser: a new agent, even next to one of its kind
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
  tmux switch-client -c "$2" -t "$1" \; select-window -t "$1" \; select-pane -t "$1" \; \
    set-option -p -t "$1" @cs_seen "$(date +%s)"
}

# focus_pane <found> <window> <client> <pane>
# Hidden when it is <pane>, else focused (select-pane also brings a float to the front) or jumped to.
focus_pane() {
  [ "$1" = "$4" ] && {
    park_float "$1"
    return
  }
  [ "$(tmux display-message -p -t "$1" '#{window_id}')" = "$2" ] && {
    tmux select-pane -t "$1" \; set-option -p -t "$1" @cs_seen "$(date +%s)"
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

# work_dir <dir>
# Outside a repo <dir> itself, else the nearest directory up to the repo root holding a module
# marker, else the root. The walk stops once the path leaves the root, so an odd path cannot loop.
work_dir() {
  local root d="$1" m
  root="$(git -C "$1" rev-parse --show-toplevel 2>/dev/null)" || {
    printf '%s' "$1"
    return
  }
  while [ "${d#"$root"/}" != "$d" ]; do
    for m in $(get_tmux_option @cs_module_markers 'package.json Cargo.toml go.mod pyproject.toml'); do
      [ -e "$d/$m" ] && {
        printf '%s' "$d"
        return
      }
    done
    d="${d%/*}"
  done
  printf '%s' "$root"
}

# find_agent_pane <id>
# The agent pane of any kind keyed on <id> the plugin last focused, @cs_seen being stamped on spawn,
# show, focus and jump. ponytail: a mouse click does not stamp it, a pane-focus-in hook would.
find_agent_pane() {
  tmux list-panes -a -F $'#{pane_id}\t#{@cs_kind}\t#{@cs_id}\t#{@cs_seen}' 2>/dev/null |
    awk -F'\t' -v i="$1" '$2 != "" && $2 != "float" && $3 == i && (p == "" || $4 + 0 > s) { s = $4 + 0; p = $1 }
      END { if (p != "") print p }'
}

# toggle_agent <client> <pane>
# Returns 2 when there is no agent to toggle.
toggle_agent() {
  local win path kind found
  IFS=$'\t' read -r win path kind < <(tmux display-message -p -t "$2" \
    $'#{window_id}\t#{pane_current_path}\t#{@cs_kind}')
  found="$2"
  [ -z "$kind" ] || [ "$kind" = float ] &&
    found="$(find_agent_pane "$(session_hash "$(work_dir "$path")")")"
  [ -n "$found" ] || return 2
  focus_pane "$found" "$win" "$1" "$2"
}

# spawn_agent <agent> <pane>
# Spawns a new <agent> keyed on <pane>'s working directory from its options, even when one is
# already there: a second agent started from the main checkout can move itself to a worktree.
spawn_agent() {
  local win path cmd args slug
  slug="$(agent_slug <<<"$1")"
  IFS=$'\t' read -r win path < <(tmux display-message -p -t "$2" $'#{window_id}\t#{pane_current_path}')
  path="$(work_dir "$path")"
  cmd="$(get_tmux_option "@cs_${slug}_command" "$slug")"
  args="$(get_tmux_option "@cs_${slug}_args" '')"
  spawn_float "$slug" "$(session_hash "$path")" "$path" "$win" "$cmd${args:+ $args}"
}

# pick <window> <geometry> <title> <picker args...>
# Runs the picker in a modal float over the shown panes (-K: even the prefix goes to fzf, -A:
# above a zoomed pane) and prints what it selected. The geometry cascades when @cs_cascade is set.
pick() {
  local sel win="$1" geo title="$3"
  geo="$(cascade_geometry "$1" "$2")"
  shift 3
  sel="$(mktemp)"
  # shellcheck disable=SC2086 # deliberate split of the geometry args
  tmux new-pane -W -O -K -A -t "$win" $geo -T "$title" "$DIR/picker.sh $* '$sel'"
  cat "$sel"
  rm -f "$sel"
}

# choose <client> <pane>
# A single agent in @cs_agents is spawned without the chooser.
choose() {
  local sel agents
  agents="$(list_agents)"
  [ "$(wc -l <<<"$agents")" -eq 1 ] && {
    spawn_agent "$agents" "$2"
    return
  }
  sel="$(pick "$(tmux display-message -p -t "$2" '#{window_id}')" "$CHOOSE_GEO" ' spawn ' --choose)"
  [ -n "$sel" ] && picked "$sel" "$1" "$2"
}

# picked <selection> <client> <pane>
# A selection is either `+<agent>` from the chooser, or a pane. A code-spawn pane picked
# is stacked on top of the shown ones; a parked one is shown in the window it was last shown in,
# or else the current one.
picked() {
  local win session origin
  [ "${1#+}" != "$1" ] && {
    spawn_agent "${1#+}" "$3"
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
spawn) choose "$2" "$3" ;;
list) list "$2" "$3" "$4" ;;
park) park_cs "$2" ;;
esac
exit 0