#!/usr/bin/env bash
# Status helper for Mistral Vibe: one line per running Vibe, see the contract in picker.sh.
#
# Each live session holds a lock naming its `vibe-app-server` pid, on the tty of the pane.
# Its state is the snapshot of the current generation, then the journal written since:
# the last envelope gives running / idle, and an approval or a question waits from its
# `callback_registered` to its `callback_resolved` (the envelope's activeCallbacks stays
# empty meanwhile). These are internal Vibe files: a missing one gives a blank status.
#
#   Line: tty \t pid \t status \t seen-at
set -uo pipefail
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=../helpers.sh
. "$DIR/helpers.sh"

root="$HOME/.vibe/logs/session"

# session_status <session-dir>
# Prints status \t seen-at.
session_status() {
  local gen snap js journal seen=''
  gen="$(jq -r .generation "$1/CURRENT" 2>/dev/null)"
  snap="$1/generations/$gen/projection-state.json"
  [ -f "$snap" ] || snap=/dev/null
  js=("$1"/journal/*.jsonl)
  journal="${js[${#js[@]}-1]}"
  [ -f "$journal" ] && seen="$(file_mtime "$journal")" || journal=/dev/null
  # The journal is slurped as a string so that a line caught mid-write is skipped, not fatal.
  jq -rn --slurpfile snap "$snap" --rawfile journal "$journal" --arg seen "$seen" '
    ($snap[0].snapshot // {}) as $s
    | reduce ($journal | split("\n")[] | fromjson? // empty) as $e (
        { st: $s.session.status.type, pend: ($s.activeCallbacks // [] | length), cb: {} };
        if $e.type == "callback_registered" then .cb[$e.payload.callback_id] = 1
        elif $e.type == "callback_resolved" then
          if .cb[$e.payload.callback_id] then del(.cb[$e.payload.callback_id]) else .pend -= 1 end
        elif $e.type == "projection_delta" then
          ([$e.payload.delta[] | select(.op == "set_envelope") | .state.session.status.type] | last) as $t
          | if $t then .st = $t else . end
        else . end)
    | [ if (.cb | length) + .pend > 0 then "waiting" elif .st == "running" then "busy" else (.st // "idle") end, $seen ]
    | @tsv' 2>/dev/null
}

locks=("$root"/active/*.lock.json)
[ -f "${locks[0]}" ] || exit 0
recs="$(jq -r '[.process_id, .session_id] | @tsv' "${locks[@]}" 2>/dev/null)"
[ -n "$recs" ] || exit 0

# A lock left by a crash names a dead pid, or a recycled one that is no Vibe.
ps -o pid=,tty=,comm= -p "$(printf '%s\n' "$recs" | cut -f1 | paste -sd, -)" 2>/dev/null |
  while read -r pid tty comm; do
    [[ $comm == *vibe* ]] || continue
    sid="$(printf '%s\n' "$recs" | awk -F'\t' -v p="$pid" '$1 == p { print $2; exit }')"
    printf '%s\t%s\t%s\n' "$tty" "$pid" "$(session_status "$root/unified/$sid")"
  done
exit 0
