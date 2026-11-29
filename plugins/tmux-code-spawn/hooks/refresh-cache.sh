#!/usr/bin/env bash
# Refresh the picker's Claude cache whenever this agent changes state, so the
# picker's first frame (painted from the cache) stays honest.
#
#   refresh-cache.sh [delay]   seconds to wait first, e.g. for the process to exit on SessionEnd
#
# Never fails and never prints: hook output lands in the transcript.

# Outside tmux, agents.sh lists nothing and would overwrite a good cache with an empty one.
[ -n "${TMUX:-}" ] || exit 0

# The tmux side publishes its scripts path, wherever it is installed.
cs="$(tmux show-option -gqv @cs_script 2>/dev/null)"
picker="${cs%/*}/picker.sh"
[ -n "$cs" ] && [ -x "$picker" ] || exit 0

# Detached, so the turn never waits. Concurrent refreshes are safe: --list renames a temp file over the cache.
delay="${1:-0}"
( { [ "$delay" != 0 ] && sleep "$delay"; "$picker" --list claude; } >/dev/null 2>&1 & )

exit 0
