#!/usr/bin/env bash
# tmux-code-spawn: reads the user options and installs the key bindings and hooks.

CURRENT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/helpers.sh
. "$CURRENT_DIR/scripts/helpers.sh"

cs="$CURRENT_DIR/scripts/cs.sh"
# For user bindings (resize, window nav) and the Claude Code hooks.
tmux set-option -g @cs_script "$cs"

bind_option() {
  local key
  key="$(get_tmux_option "$1" '')"
  [ -n "$key" ] && tmux bind-key "$key" run-shell "$cs $2 '#{q:client_name}'"
}

bind_option @cs_claude_key 'key claude'
bind_option @cs_claude_dir_key 'key claude-dir'
bind_option @cs_float_key 'key float'
bind_option @cs_nvim_key 'key nvim'
bind_option @cs_claude_list_key 'list claude'
bind_option @cs_float_list_key 'list float'

# A fixed index keeps the user's own hooks and survives a config reload.
tmux set-hook -g 'client-session-changed[42]' \
  "run-shell -b \"$cs escape '#{q:client_name}' '#{q:session_name}' '#{q:client_last_session}'\""

if [ "$(get_tmux_option @cs_forward_bell 'on')" = on ]; then
  tmux set-hook -g 'alert-bell[42]' "run-shell -b \"$cs bell '#{q:hook_session_name}'\""
else
  tmux set-hook -gu 'alert-bell[42]'
fi
