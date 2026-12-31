#!/usr/bin/env bash
# fzf picker over panes: agent, float and nvim modes, plus the spawn chooser.
#
#   picker.sh <mode> <client> <sel-file>   interactive. A code-spawn pane is written
#                                          to <sel-file> for cs.sh to show; any other
#                                          is focused on <client>. In agent mode,
#                                          ctrl-n turns it into the chooser
#   picker.sh --choose <sel-file>          the spawn chooser: writes `+<agent>`
#   picker.sh --list <mode>                print the rows and refresh the cache
#   picker.sh --preview <pane>             capture <pane> without trailing blank lines,
#                                          which would leave fzf's `follow` on padding
#   picker.sh --copy <text>                copy <text> to the clipboard
#   picker.sh --kill <arg>                 kill what a row stands for: a pane id or a pid
#
# Rows: pane_id \t kill-arg \t location \t displayed columns...
set -uo pipefail
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=helpers.sh
. "$DIR/helpers.sh"

# statuses
# Every agent's status helper: @cs_<agent>_status, else the bundled one named after the agent or
# its command. Agents sharing a command share its helper, which runs once. A helper
# prints one line per live agent, its tty as `ps` prints it, its last activity in epoch seconds
# (empty when unknown) and a status of waiting, idle or busy:
#   Line: tty \t pid \t status \t seen-at
# picker.sh tags each line with the command name.
statuses() {
  local agent bin helper
  for agent in $(list_agents | agent_slug); do
    bin="$(agent_bin "$agent")"
    helper="$(get_tmux_option "@cs_${agent}_status" "$DIR/status/$agent.sh")"
    [ -x "$helper" ] || helper="$DIR/status/$bin.sh"
    [ -x "$helper" ] && printf '%s\t%s\n' "$bin" "$helper"
  done | sort -u | while IFS=$'\t' read -r bin helper; do
    "$helper" 2>/dev/null </dev/null | awk -v a="$bin" '{ print a "\t" $0 }'
  done
}

# Agent panes the plugin spawned, loose agents found by a process scan, and the statuses,
# joined on the pane. The scan matches the basename of an agent's command, or of the script
# an interpreter runs. An agent shows as its command name, its pid is what ctrl-x kills.
#   Row: pane_id \t kill-arg \t loc \t icon \t kind \t age \t spot \t path
rows_agent() {
  local agent bases='' sort_keys='-k2,2n -k1,1n'
  for agent in $(list_agents | agent_slug); do
    bases="$bases $(agent_bin "$agent")"
  done
  # status: rank asc (what needs you floats up), then age asc so whatever just went idle sits
  # at the top of its group. recent: age asc alone.
  [ "$(get_tmux_option @cs_agent_sort 'status')" = recent ] && sort_keys='-k1,1n'
  awk -F'\t' -v OFS='\t' -v bases="$bases" -v home="$HOME" -v now="$(date +%s)" '
    function base(s) { sub(/.*\//, "", s); return s }
    function agent_pane(p) { return kind[p] != "" && kind[p] != "float" }
    BEGIN {
      n = split(bases, b, " ")
      for (i = 1; i <= n; i++) agent_of[b[i]] = b[i]
    }
    FNR == 1 { f++ }
    f == 1 { pane_of[$2] = $1; kind[$1] = $3; loc[$1] = $4; spot[$1] = $5; path[$1] = $6; order[++np] = $1; next }
    f == 2 {
      n = split($0, w, " ")
      p = pane_of["/dev/" w[2]]
      if (p == "" || p in scan) next
      a = agent_of[base(w[3])]
      if (a == "" && n > 3) a = agent_of[base(w[4])]
      if (a != "") { scan[p] = a; pid[p] = w[1] }
      next
    }
    {
      p = pane_of["/dev/" $2]
      if (p == "" || p in st) next
      st[p] = $4; seen[p] = $5; scan[p] = $1; pid[p] = $3
    }
    END {
      for (i = 1; i <= np; i++) {
        p = order[i]
        if (!agent_pane(p) && !(p in scan)) continue
        has = p in st   # tested first: reading st[p] would create it
        s = st[p]
        if      (!has)           { icon = "\033[90m●\033[0m        "; rank = 2 }  # grey   - no status helper
        else if (s == "waiting") { icon = "\033[33m●\033[0m waiting"; rank = 0 }  # yellow - needs input
        else if (s == "idle")    { icon = "\033[32m●\033[0m idle   "; rank = 1 }  # green  - done, your turn
        else if (s == "busy")    { icon = "\033[31m●\033[0m working"; rank = 3 }  # red    - busy, leave it
        else                     { icon = "\033[90m●\033[0m   ?    "; rank = 2 }  # grey   - unrecognised status

        secs = (seen[p] != "") ? now - seen[p] : 1e12   # unknown activity sorts last
        mins = int(secs / 60)
        if      (seen[p] == "") age = "-"
        else if (mins < 60)     age = mins "m"
        else if (mins < 2880)   age = int(mins / 60) "h"
        else                    age = int(mins / 1440) "d"
        dir = path[p]
        if (index(dir, home) == 1) dir = "~" substr(dir, length(home) + 1)

        print secs, rank, p, agent_pane(p) ? p : pid[p], loc[p], icon, (p in scan) ? scan[p] : kind[p],
          sprintf("%5s", age), spot[p], dir
      }
    }
  ' <(tmux list-panes -a -F "#{pane_id}"$'\t'"#{pane_tty}"$'\t'"#{@cs_kind}"$'\t'"$LOC_FMT"$'\t'"$SPOT_FMT"$'\t'"#{pane_current_path}") \
    <(ps -axo pid=,tty=,args=) <(statuses) |
    sort -t$'\t' $sort_keys | cut -f3-
  # The age column mixes units ("5m", "3h", "2d"), so the sort runs on leading seconds and rank
  # columns, cut off once they have served.
}

# Joined on tty: pane_current_command misses an nvim spawned from yazi.
rows_nvim() {
  awk -v OFS='\t' -v home="$HOME" '
    NR == FNR { if ($2 ~ /(^|\/)nvim$/) tty["/dev/" $1]; next }
    $1 in tty { sub("^" home, "~", $5); print $2, "", $3, $4, $5 }
  ' <(ps -axo tty=,args=) FS='\t' \
    <(tmux list-panes -a -F "#{pane_tty}"$'\t'"#{pane_id}"$'\t'"$LOC_FMT"$'\t'"$SPOT_FMT"$'\t'"#{pane_current_path}")
}

# Shown and parked alike. Columns: the session it belongs to, where it is, its path.
rows_float() {
  tmux list-panes -a -f '#{==:#{@cs_kind},float}' \
    -F "#{pane_id}"$'\t'"#{pane_id}"$'\t'"$LOC_FMT"$'\t'"#{@cs_id}"$'\t'"$SPOT_FMT"$'\t'"#{pane_current_path}" |
    awk -F'\t' -v OFS='\t' -v home="$HOME" '{ sub("^" home, "~", $6); print }'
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
  # Killing the pid keeps the shell of a loose pane that hosted an agent; a code-spawn pane
  # is killed whole, and a parked one takes its store window along.
  [ -n "${2:-}" ] || exit 0
  if [ "${2#%}" != "$2" ]; then tmux kill-pane -t "$2"; else kill "$2"; fi
  exit 0
  ;;
--choose)
  sel=$(list_agents)
  [ "$(wc -l <<<"$sel")" -gt 1 ] && sel=$(FZF_DEFAULT_OPTS='' fzf --reverse --cycle --header='enter: spawn' <<<"$sel")
  [ -n "$sel" ] && printf '+%s' "$sel" >"${2:-/dev/null}"
  exit 0
  ;;
esac

mode="$1" client="$2" sel_file="$3"
command -v fzf >/dev/null 2>&1 || {
  tmux display-message "tmux-code-spawn: fzf is required for the picker"
  exit 0
}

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
[ "$mode" = agent ] && {
  header="$header · ctrl-n: new"
  sync_opts+=(--bind "ctrl-n:become($self --choose '$sel_file')")
}

# The reload after a kill waits a beat so the process is gone when the rows are listed.
sel=$("${list_cmd[@]}" | fzf --ansi --delimiter='\t' --with-nth=4.. \
  --reverse --cycle --header="$header" \
  --preview="$self --preview {1}" --preview-window='top,70%,follow' \
  --bind="ctrl-x:execute-silent($self --kill {2})+reload(sleep 0.3; $self --list $mode)" \
  --bind="ctrl-y:execute-silent($self --copy {3})+abort" \
  --bind='change:first' \
  ${sync_opts[@]+"${sync_opts[@]}"} \
  ${extra_opts[@]+"${extra_opts[@]}"})

[ -n "$sel" ] || exit 0
pane="${sel%%$'\t'*}"

# A code-spawn pane is shown or jumped to by cs.sh, once the popup is gone.
[ -n "$(tmux display-message -p -t "$pane" '#{@cs_kind}' 2>/dev/null)" ] && {
  printf '%s' "$pane" >"$sel_file"
  exit 0
}
tmux switch-client -c "$client" -t "$pane" \; select-window -t "$pane" \; select-pane -t "$pane" 2>/dev/null
exit 0
