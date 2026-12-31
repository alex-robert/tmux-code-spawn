#!/usr/bin/env bash
# Checks the parsing of @cs_agents: bash tests/agents.sh
. "$(dirname "${BASH_SOURCE[0]}")/../scripts/helpers.sh"

get_tmux_option() {
  case "$1" in
  @cs_agents) printf '%s' "$AGENTS" ;;
  @cs_claude_opus_command) printf '%s' '/usr/bin/claude --model opus' ;;
  *) printf '%s' "$2" ;;
  esac
}

check() {
  [ "$1" = "$2" ] || {
    printf 'expected: %s\ngot: %s\n' "$2" "$1"
    exit 1
  }
}

AGENTS='claude  vibe'
check "$(list_agents)" $'claude\nvibe'
AGENTS='Claude Opus, Mistral 5,, cursor-agent '
check "$(list_agents)" $'Claude Opus\nMistral 5\ncursor-agent'
check "$(list_agents | agent_slug)" $'claude_opus\nmistral_5\ncursor-agent'
AGENTS='Claude Opus,'
check "$(list_agents)" 'Claude Opus'
check "$(agent_bin claude_opus)" claude
check "$(agent_bin vibe)" vibe
echo ok
