#!/usr/bin/env bash
# tmux-code-spawn: reads the user options and installs the key bindings.

CURRENT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/helpers.sh
. "$CURRENT_DIR/scripts/helpers.sh"

cs="$CURRENT_DIR/scripts/cs.sh"

bind_option() {
  local key
  key="$(get_tmux_option "$1" '')"
  [ -n "$key" ] && tmux bind-key "$key" run-shell "$cs $2 '#{q:client_name}' '#{pane_id}'"
}

bind_option @cs_claude_key 'key claude'
bind_option @cs_claude_dir_key 'key claude-dir'
bind_option @cs_float_key 'key float'
bind_option @cs_nvim_list_key 'list nvim'
bind_option @cs_claude_list_key 'list claude'
bind_option @cs_float_list_key 'list float'

# Parks a code-spawn pane. Elsewhere the default `d` still detaches, any other key does nothing.
park_key="$(get_tmux_option @cs_park_key 'd')"
otherwise=()
[ "$park_key" = d ] && otherwise=(detach-client)
[ -n "$park_key" ] && tmux bind-key "$park_key" if-shell -F '#{@cs_kind}' "run-shell \"$cs park '#{pane_id}'\"" \
  ${otherwise[@]+"${otherwise[@]}"}