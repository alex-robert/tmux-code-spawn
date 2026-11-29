#!/usr/bin/env bash
# Shared helpers for tmux-code-spawn.

SIZES=(60 80 95)

# get_tmux_option <option-name> <default>
# The global option value, or the default when unset. An option set to '' stays empty.
get_tmux_option() {
  if [ -n "$(tmux show-option -gq "$1" 2>/dev/null)" ]; then
    tmux show-option -gqv "$1"
  else
    printf '%s' "$2"
  fi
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

# client_session <client>
client_session() {
  tmux display-message -p -c "$1" '#{client_session}' 2>/dev/null
}

# popup_kind <session>
# 'claude' for cs-claude-*, 'float' for cs-float-*, empty outside a popup session.
popup_kind() {
  [[ "$1" == cs-*-* ]] || return 0
  local rest="${1#cs-}"
  printf '%s' "${rest%%-*}"
}

# popup <client> <kind> <title> <command>
# display-popup on <client> at <kind>'s size in the cycle. Right after another popup
# closed, tmux rejects a new one mid-teardown (it returns at once), so a fast
# failure is retried. A popup that opened blocks while in use.
popup() {
  local pct before rc args
  pct="${SIZES[$(get_tmux_option "@cs_$2_size_idx" 1)]}%"
  args=(-c "$1" -xC -yC -w "$pct" -h "$pct")
  [ -n "$3" ] && args+=(-T "$3")
  for _ in $(seq 1 40); do
    before=$SECONDS
    tmux display-popup "${args[@]}" -E "$4"
    rc=$?
    { [ "$rc" -eq 0 ] || [ $((SECONDS - before)) -ge 1 ]; } && return "$rc"
    sleep 0.1
  done
}

# ensure_session <name> <dir> [command]
ensure_session() {
  tmux has-session -t "=$1" 2>/dev/null && return 0
  [ -d "$2" ] || {
    tmux display-message "tmux-code-spawn: $2 no longer exists"
    return 1
  }
  tmux new-session -d -s "$1" -c "$2" ${3:+"$3"} &&
    tmux set-option -t "=$1:" status off &&
    tmux set-option -t "=$1:" detach-on-destroy on
}

# open_popup <client> <session>
# Shows <session> in a popup on <client>, recorded as its outer client.
open_popup() {
  tmux set-option -t "=$2:" @cs_outer "$1"
  local kind
  kind="$(popup_kind "$2")"
  popup "$1" "$kind" "$(get_tmux_option "@cs_${kind}_title" '')" "tmux attach-session -t '=$2'"
}

# outer_client <session> [inner-client]
# The real client behind a popup on <session>: the one that opened it, or else any
# client outside a popup session.
outer_client() {
  local recorded
  recorded="$(tmux show-option -qv -t "=$1:" @cs_outer 2>/dev/null)"
  tmux list-clients -F $'#{client_name}\t#{client_session}' 2>/dev/null |
    awk -F'\t' -v me="${2:-}" -v rec="$recorded" '
      $1 == me || $2 ~ /^cs-/ { next }
      $1 == rec { hit = $1 }
      !any { any = $1 }
      END { print hit ? hit : any }'
}

# close_popup <inner-client>
# Detaches the popup's client and waits past the teardown, so the outer client can
# show the next popup. One opened during the teardown never receives input.
close_popup() {
  tmux detach-client -t "$1"
  for _ in $(seq 1 100); do
    tmux list-clients -F '#{client_name}' 2>/dev/null | grep -qxF "$1" || break
    sleep 0.05
  done
  sleep 0.1
}
