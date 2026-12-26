# tmux-code-spawn

A tmux plugin that spawns floating panes: code agent per repository or per directory, float terminal per session, and fzf pickers to jump between agents, floats and running nvim instances.
Basically, a floating pane manager and switcher, to orchestrate your modern agentic developer workflow.

*Initially forked and heavily instpired by [tmux-claude-hatch](https://github.com/craftzdog/tmux-claude-hatch) by Takuya Matsuyama.*

![demo](assets/demo.gif)

## Features

- Global picker for your code agents (claude, vibe, any other by configuration), with a kind column, live preview, and live status (`working` / `waiting` / `idle`) for Claude Code and Vibe
  - Shows or hides the agent of the current repo or directory with `@cs_agent_key`, or opens a chooser to spawn one, keyed on the repo or on the directory
  - Smart jump: selecting a hidden agent switches your client to the window it was last shown in, and shows it there
- Global picker to retrieve your throw-away floating terminals, hidden or shown
  - Same smart jump mechanics as agent picker
- A picker to switch to any running nvim instance
- Quick kill an agent or a float from the picker with `ctrl+x`
- Floating panes, not popups: non-modal, resized and moved with the native tmux bindings and the mouse, and no nested tmux client. Pickers are modal floating panes

| Agent float                                 | Agent picker                                  |
| ------------------------------------------- | --------------------------------------------- |
| ![agent float](assets/agent-popup.png)      | ![agent picker](assets/claude-picker.png)     |
| **Float**                                   | **Nvim picker**                               |
| ![float](assets/float.png)                  | ![nvim picker](assets/nvim-picker.png)        |

A code-spawn pane is identified by its pane options `@cs_kind` (an agent name like `claude` or `vibe`, or `float`) and `@cs_id` (a hash of the repo or directory path, or the parent session).
Hidden panes are parked in a background session `cs-store`, never attached: a single `cs-` entry hides it from session pickers like *sesh*.

## Prerequisites

- tmux >= 3.8 (floating panes), bash, macOS or Linux
- [fzf](https://github.com/junegunn/fzf) for the pickers
- [jq](https://jqlang.org/) for the agent statuses, and [Claude Code](https://claude.com/claude-code) >= 2.1.139 for the `claude` ones

## Installation

Add to your tmux config:

```tmux
set -g @cs_agent_key      'i'
set -g @cs_agent_list_key 'u'
set -g @cs_float_key      'f'
set -g @cs_nvim_list_key  'e'

set -g @plugin 'alex-robert/tmux-code-spawn'   # tpm
# run-shell ~/clone/path/code_spawn.tmux       # or a manual clone
```

**No key is bound unless its option is set.**
Key options are read when the plugin loads: set them before tpm's `run` line, or before your `run-shell` line for a manual clone.

**`prefix + d` is rebound**: it hides a code-spawn pane, and detaches as usual anywhere else. Set `@cs_park_key` to move it to another key, or to `''` to keep tmux's own binding.

### Upgrading from the claude-only version

- `@cs_claude_key`, `@cs_claude_dir_key` and `@cs_claude_list_key` are gone: use `@cs_agent_key` and `@cs_agent_list_key`, the dir-keyed variant is in the spawn chooser
- `@cs_claude_list_title` is now `@cs_agent_list_title`, `@cs_claude_sort` is now `@cs_agent_sort`, and `--kill` takes the row's `{2}` alone (drop `$CS_MODE` from custom bindings)

### Upgrading from the popup version

- Run `tmux kill-server`: the old version installed a `client-session-changed` hook that a config reload does not remove, and its `cs-claude-*` / `cs-float-*` sessions are not picked up
- `@cs_*_size_idx` and `@cs_script` are gone, so are the `size` and `window` commands: drop the bindings that used them, resize floats with the native bindings and the mouse, navigate windows with plain `previous-window` / `next-window`

## Usage

**kind** means what runs in the floating pane: an agent listed in `@cs_agents` (`claude`, `vibe` by default), or `float`.
Pickers have a third kind: `nvim`.

A code-spawn pane is either shown, floating in a window, or hidden (parked in `cs-store`). Hiding keeps the process running, and the pane comes back with its size and position (clamped to the window it is shown in). `ctrl-x` in a picker or `kill-pane` destroys it.

| Key                                     | Action                                                                    |
| --------------------------------------- | ------------------------------------------------------------------------- |
| `@cs_<kind>_key`, not created yet       | Float: spawn it. Agent: open the spawn chooser                            |
| `@cs_<kind>_key`, hidden                | Show it in the current window                                             |
| `@cs_<kind>_key`, shown in this window  | Focus it and bring it to the front                                        |
| `@cs_<kind>_key`, shown in another window | Jump to that window                                                     |
| `@cs_<kind>_key`, focused on it         | Hide it                                                                   |
| `@cs_<mode>_list_key`                   | Open the picker (`agent`, `float`, `nvim`)                                |
| `prefix` + `d` (`@cs_park_key`)         | Hide the focused code-spawn pane, whatever its kind, detach anywhere else |

`<kind>` is `agent` or `float`. `@cs_agent_key` looks for an agent of any kind keyed on the current directory, then on its repo root. The spawn chooser lists every agent of `@cs_agents` twice: keyed on the repo root, or on the directory. A float is keyed on the session.

Floats stack: spawning or showing one, or picking one in a picker, puts it on top of the floats already shown. Cancelling a picker leaves them as they were.

Several clients on the same window all see a shown pane, and a pane has one place at a time: there is no per-client view like a popup had.

In a picker:

| Key      | Action                                                                        |
| -------- | ----------------------------------------------------------------------------- |
| `enter`  | Jump: a hidden pane is shown (smart jump), a shown one or any other pane is focused |
| `ctrl-x` | Kill the agent or the float (not available for nvim). A loose agent, not spawned by the plugin, is killed by pid: its shell stays |
| `ctrl-n` | Agent picker only: open the spawn chooser                                     |
| `ctrl-y` | Copy the location (e.g. `main:1.2`, or the pane id `%42` for a hidden pane) and close |

## Options and defaults

```tmux
set -g @cs_agent_key         ''         # keys, each bound only when set
set -g @cs_agent_list_key    ''
set -g @cs_float_key         ''
set -g @cs_float_list_key    ''
set -g @cs_nvim_list_key     ''
set -g @cs_park_key          'd'        # hide key, see above
set -g @cs_agents            'claude vibe' # agents offered by the spawn chooser
set -g @cs_<agent>_command   '<agent>'  # command run in new agent panes
set -g @cs_<agent>_args      ''         # extra args, e.g. '--dangerously-skip-permissions'
set -g @cs_<agent>_title     ''         # pane titles in @cs_title, see below
set -g @cs_<agent>_status    ''         # status helper, defaults to the bundled scripts/status/<agent>.sh
set -g @cs_float_title       ''
set -g @cs_agent_sort        'status'   # agent order: 'status' or 'recent'
set -g @cs_agent_list_title  ' agent '  # picker titles
set -g @cs_float_list_title  ' float '
set -g @cs_nvim_list_title   ' nvim '
set -g @cs_fzf_options       ''         # extra fzf options for every picker
set -g @cs_picker_cache      'on'       # paint the first frame from a cache
```

Floating panes use the pane border options: `pane-border-lines`, and `pane-border-status` (`top-floating` or `bottom-floating` to show it on floating panes only).
The title goes in the pane option `@cs_title` rather than the pane title, which Claude overwrites. Show it from your `pane-border-format`:

```tmux
set -g pane-border-format ' #{?#{@cs_title},#{@cs_title},#{pane_title}} '
```

Pickers are modal floating panes with the same border style, their title in the pane title. While a picker is open every key goes to fzf, the prefix included.

## Customizations

### Adding an agent

Agents are configuration: add its name to `@cs_agents`, and set `@cs_<agent>_command` when the command is not the name itself.

```tmux
set -g @cs_agents         'claude vibe kilo'
set -g @cs_vibe_args      '--continue'
set -g @cs_kilo_command   '~/.local/bin/kilo'
```

The agent picker joins on the pane:

- The panes the plugin spawned, any agent, from their `@cs_kind`
- A process scan for loose agents: a process on a pane's tty whose command, or script for an interpreter, has the basename of an agent's command
- The agents' statuses, from their status helper

A status helper is any executable printing one tab-separated line per live agent: its tty as `ps` prints it, its pid, a status (`waiting`, `idle` or `busy`) and its last activity in epoch seconds, or empty. `claude` and `vibe` read the agent's own session files and ship in `scripts/status/`. An agent without a helper shows a grey dot, sorted after the idle ones.

### Customizing the pickers

`@cs_fzf_options` is passed straight to fzf. `$CS_PICKER` and `$CS_MODE` are exported for bindings that reload the list. A vim-style example:

```tmux
set -g @cs_fzf_options "\
  --prompt 'nav> ' \
  --bind 'j:down' \
  --bind 'k:up' \
  --bind 'q:abort' \
  --bind 'x:execute-silent(\$CS_PICKER --kill {2})+reload(sleep 0.3; \$CS_PICKER --list \$CS_MODE)' \
  --bind 'i:unbind(j,k,q,i,a,x)+change-prompt(filter> )' \
  --bind 'a:unbind(j,k,q,i,a,x)+change-prompt(filter> )' \
  --bind 'esc:rebind(j,k,q,i,a,x)+change-prompt(nav> )'"
```

## License

[MIT](LICENSE).
Original work © Takuya Matsuyama.
