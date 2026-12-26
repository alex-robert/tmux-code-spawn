#!/usr/bin/env bash
# Status helper for Claude Code: one line per running Claude, see the contract in picker.sh.
#
# Claude self-reports its status: each session writes its own state to disk. We
# read those files, falling back to `claude agents --json`. So this needs no
# Claude Code hooks, and no `pane_current_command` scan - on macOS a pane reports
# its parent shell there, never the `claude` child running inside it.
#
# Identity is the Claude process, not the tmux session. Joining pid -> tty -> pane
# is what lets several Claudes in one project (same cwd, same session, different
# windows) each get a row of their own.
#
#   Row: pane_id \t pid \t loc \t icon \t age \t spot \t path   (see picker.sh)
set -uo pipefail
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=../helpers.sh
. "$DIR/helpers.sh"

# session_recs
# `procStart` lets render() tell a live agent from a stale file; `statusUpdatedAt`
# feeds the age column. The files are an internal Claude Code detail, so a missing
# directory or a file caught mid-write fails this, and the caller asks the CLI.
#
#   Rec: pid \t status \t session-id \t cwd \t seen-at \t proc-start
session_recs() {
  local files
  files=("${CLAUDE_CONFIG_DIR:-$HOME/.claude}"/sessions/*.json)
  [ -f "${files[0]}" ] || return 1
  jq -r 'select(.kind == "interactive")
    | ((.statusUpdatedAt // .updatedAt) as $t | if $t then ($t / 1000 | floor) else "" end) as $seen
    | [.pid, .status, .sessionId, .cwd, $seen, .procStart] | @tsv' "${files[@]}" 2>/dev/null
}

# cli_recs
# Fallback when the session files can't be read. It has already dropped dead
# agents, so proc-start stays empty. It reports no last-activity time either; the
# transcript's mtime stands in for it.
cli_recs() {
  $(get_tmux_option @cs_claude_command 'claude') agents --json 2>/dev/null |
    jq -r '.[] | select(.kind == "interactive") | [.pid, .status, .sessionId, .cwd] | @tsv' 2>/dev/null |
    while IFS=$'\t' read -r pid status sid cwd; do
      printf '%s\t%s\t%s\t%s\t%s\t\n' "$pid" "$status" "$sid" "$cwd" "$(claude_transcript_mtime "$sid")"
    done
}

# proc_starts <recs>
# Linux only: Claude records field 22 of /proc/<pid>/stat as proc-start there.
# Strip greedily past ") " first - field 2 is the parenthesised command name and
# may itself contain ") " - which leaves field 22 as the 20th of what remains.
proc_starts() {
  printf '%s\n' "$1" | cut -f1 | while IFS= read -r pid; do
    IFS= read -r stat 2>/dev/null <"/proc/$pid/stat" || continue
    # shellcheck disable=SC2086 # deliberate split into positional parameters
    set -- ${stat##*) }
    [ $# -ge 20 ] && printf 'S\t%s\t%s\n' "$pid" "${20}"
  done
}

# render <recs> <verify>
# Tagged streams into one awk: pid->tty+start, and the agents. One `ps` serves the
# join and the check, which matters on macOS where each call costs over 100ms.
#
# With <verify> set, the recs came from the session files and liveness is on us -
# ctrl-x kills the pid on the row. A crashed Claude leaves its file behind and the
# pid may since have been recycled, so a rec counts only while that pid still has
# the start time the file recorded: `ps lstart` in UTC, or /proc on Linux. A rec
# missing a field, or not one pid verified, means the format moved on: fail, so
# the caller falls back to the CLI.
render() {
  {
    # Rejoining the fields with single spaces undoes the padding of a
    # single-digit day ("Sep  1").
    TZ=UTC LC_ALL=C ps -o pid=,tty=,lstart= -p "$(printf '%s\n' "$1" | cut -f1 | paste -sd, -)" 2>/dev/null |
      awk '{ print "P\t" $1 "\t" $2 "\t" $3 " " $4 " " $5 " " $6 " " $7 }'
    [ -r /proc/self/stat ] && proc_starts "$1"
    printf '%s\n' "$1" | sed $'s/^/A\t/'
  } | awk -F'\t' -v verify="$2" '
    $1 == "P" { tty_of[$2] = $3; start[$2] = $4; next }
    $1 == "S" { start[$2] = $3; next }
    $1 == "A" && $2 != "" {
      if (verify) {
        if ($3 == "" || $4 == "" || $5 == "" || $7 == "") { bad = 1; exit }
        gsub(/ +/, " ", $7)
        if (start[$2] != $7) next   # stale file: dead, or the pid was recycled
      }
      live++
      if (tty_of[$2] != "") print tty_of[$2] "\t" $2 "\t" $3 "\t" $6
    }
    END { exit (bad || !live) }
  '
}

{ recs="$(session_recs)" && out="$(render "$recs" 1)"; } ||
  { recs="$(cli_recs)" && out="$(render "$recs" '')"; } || exit 0
[ -n "$out" ] && printf '%s\n' "$out"
exit 0
