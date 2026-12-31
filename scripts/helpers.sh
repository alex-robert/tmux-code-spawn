#!/usr/bin/env bash
# Shared helpers for tmux-code-spawn.

# get_tmux_option <option-name> <default>
# The global option value, or the default when unset. An option set to '' stays empty.
get_tmux_option() {
  if [ -n "$(tmux show-option -gq "$1" 2>/dev/null)" ]; then
    tmux show-option -gqv "$1"
  else
    printf '%s' "$2"
  fi
}

# list_agents
# The names in @cs_agents, one per line: split on commas when there is one, else on spaces.
list_agents() {
  local list sep=' '
  list="$(get_tmux_option @cs_agents 'claude vibe')"
  [ "${list#*,}" != "$list" ] && sep=','
  tr "$sep" '\n' <<<"$list" | awk 'NF { $1 = $1; print }'
}

# agent_slug
# Filter: agent names to the <agent> of their options, `Claude Opus` -> `claude_opus`.
agent_slug() {
  tr '[:upper:] ' '[:lower:]_'
}

# agent_bin <slug>
# The basename of an agent's command, without its args.
agent_bin() {
  local cmd
  cmd="$(get_tmux_option "@cs_$1_command" "$1")"
  cmd="${cmd%% *}"
  printf '%s' "${cmd##*/}"
}

# session_hash <string>
# Short, stable 8-char hash for deriving a session name from a path.
session_hash() {
  local out
  if command -v md5sum >/dev/null 2>&1; then
    out="$(printf '%s\n' "$1" | md5sum)"
  elif command -v md5 >/dev/null 2>&1; then
    out="$(printf '%s\n' "$1" | md5 -q)"
  else
    out="$(printf '%s\n' "$1" | shasum)"
  fi
  out="${out%% *}"
  printf '%s' "${out:0:8}"
}

# file_mtime <path>
# GNU stat first, then BSD: each rejects the other's flag, so the fallback is unambiguous.
file_mtime() {
  stat -c %Y "$1" 2>/dev/null || stat -f %m "$1" 2>/dev/null
}

# claude_transcript_mtime <session-id>
# Stand-in for last activity in the CLI fallback, which reports none. Found by glob
# so we never reproduce Claude's cwd -> project-slug encoding.
claude_transcript_mtime() {
  local f
  for f in "${CLAUDE_CONFIG_DIR:-$HOME/.claude}"/projects/*/"$1".jsonl; do
    [ -f "$f" ] && {
      file_mtime "$f"
      return
    }
  done
}

# copy_to_clipboard <text>
# A native tool first; without one, `set-buffer -w` hands it to the terminal via OSC 52.
copy_to_clipboard() {
  local tool
  for tool in pbcopy wl-copy 'xclip -selection clipboard' 'xsel --clipboard --input'; do
    command -v "${tool%% *}" >/dev/null 2>&1 || continue
    printf '%s' "$1" | $tool 2>/dev/null && {
      tmux set-buffer -- "$1" 2>/dev/null
      return 0
    }
  done
  tmux set-buffer -w -- "$1" 2>/dev/null
}

STORE=cs-store
# new-pane geometry of a new float or picker: centered at 80% of the window.
FLOAT_GEO='-x 80% -y 80% -X 10% -Y 10%'
# shellcheck disable=SC2034 # used by cs.sh
CHOOSE_GEO='-x 40% -y 40% -X 30% -Y 30%'
# Pane location formats for the pickers: a parked pane shows as `parked` and copies as its
# pane id, since its place in the store means nothing to the user.
# shellcheck disable=SC2034 # used by the scripts sourcing this file
LOC_FMT="#{?#{==:#{session_name},$STORE},#{pane_id},#{session_name}:#{window_index}.#{pane_index}}"
# shellcheck disable=SC2034
SPOT_FMT="#{?#{==:#{session_name},$STORE},parked,#{session_name}:#{window_index}.#{pane_index}}"

# ensure_store
# The session holding parked panes. Its first window keeps it alive once every pane is shown.
ensure_store() {
  tmux has-session -t "=$STORE" 2>/dev/null || tmux new-session -d -s "$STORE" -n _keep
}

# cs_locked <command...>
# Runs <command> under a server-wide lock, so two calls cannot both create the same pane.
# ponytail: a SIGKILL inside the lock leaves it held until the server restarts.
cs_locked() {
  local rc
  tmux wait-for -L cs-lock
  "$@"
  rc=$?
  tmux wait-for -U cs-lock
  return "$rc"
}

# find_cs_pane <kind> <id>
# Filtered in awk: an id can be a session name, unsafe inside a tmux format.
find_cs_pane() {
  tmux list-panes -a -F $'#{pane_id}\t#{@cs_kind}\t#{@cs_id}' 2>/dev/null |
    awk -F'\t' -v k="$1" -v i="$2" '$2 == k && $3 == i { print $1; exit }'
}

# new_float <window> <geometry> [new-pane args...]
# Prints the id of a new floating pane. <geometry> is split into the new-pane size and position args.
new_float() {
  local win="$1" geo="$2"
  shift 2
  # shellcheck disable=SC2086 # deliberate split of the geometry args
  tmux new-pane -d -P -F '#{pane_id}' -t "$win" $geo "$@"
}

# float_geometry <pane> <window>
# The geometry <pane> was parked with, clamped to <window>, else centered at 80%. The saved
# one is the inner size from the formats, new-pane takes the outer one: border included.
float_geometry() {
  local geo
  geo="$(tmux display-message -p -t "$1" '#{@cs_geometry}')"
  [ -n "$geo" ] || {
    printf '%s' "$FLOAT_GEO"
    return
  }
  tmux display-message -p -t "$2" '#{window_width} #{window_height} #{pane-border-lines}' |
    awk -v geo="$geo" '{
      split(geo, g, " ")
      b = ($3 == "none") ? 0 : 1
      w = g[3] + 2 * b; if (w > $1) w = $1
      h = g[4] + 2 * b; if (h > $2) h = $2
      x = g[1] - b; if (x > $1 - w) x = $1 - w; if (x < 0) x = 0
      y = g[2] - b; if (y > $2 - h) y = $2 - h; if (y < 0) y = 0
      printf "-x %d -y %d -X %d -Y %d", w, h, x, y
    }'
}

# spawn_float <kind> <id> <dir> <window> [command]
# Creates and focuses a code-spawn pane in <window>. @cs_origin is the window it was last shown in.
# The geometry cascades when @cs_cascade is set: smaller and offset per float already shown.
spawn_float() {
  local pane
  [ -d "$3" ] || {
    tmux display-message "tmux-code-spawn: $3 no longer exists"
    return 1
  }
  pane="$(new_float "$4" "$(cascade_geometry "$4")" -c "$3" ${5:+"$5"})" || return
  tmux set-option -p -t "$pane" @cs_kind "$1" \; \
    set-option -p -t "$pane" @cs_id "$2" \; \
    set-option -p -t "$pane" @cs_origin "$4" \; \
    set-option -p -t "$pane" @cs_title "$(get_tmux_option "@cs_$1_title" '')" \; \
    set-option -p -t "$pane" @cs_seen "$(date +%s)" \; \
    select-pane -t "$pane"
}

# show_float <pane> <window>
# Swaps a parked <pane> with a placeholder float: unlike join-pane, it leaves the tiled layout alone.
# With @cs_cascade set, the shown pane takes the geometry of the live stack, not its saved one.
show_float() {
  local ph geo
  cascade_on && geo="$(cascade_geometry "$2")" || geo="$(float_geometry "$1" "$2")"
  ph="$(new_float "$2" "$geo" cat)" || return
  tmux swap-pane -d -s "$1" -t "$ph" && tmux select-pane -t "$1" \; set-option -p -t "$1" @cs_origin "$2" \; \
    set-option -p -t "$1" @cs_seen "$(date +%s)"
  tmux kill-pane -t "$ph"
}

# park_float <pane>
# A floating <pane> keeps its geometry in @cs_geometry for the next show: break-pane drops it.
park_float() {
  ensure_store || return
  tmux set-option -F -p -t "$1" @cs_geometry \
    '#{?pane_floating_flag,#{pane_left} #{pane_top} #{pane_width} #{pane_height},#{@cs_geometry}}'
  tmux break-pane -d -s "$1" -t "=$STORE:"
}

# shellcheck source=cascade.sh
. "${BASH_SOURCE[0]%/*}/cascade.sh"
