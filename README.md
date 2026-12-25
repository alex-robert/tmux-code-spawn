# tmux-code-spawn

A tmux plugin that spawns floating panes: code agent per repository or per directory, float terminal per session, and fzf pickers to jump between agents, floats and running nvim instances.
Basically, a floating pane manager and switcher, to orchestrate your modern agentic developer workflow.

*Forked from [tmux-claude-hatch](https://github.com/craftzdog/tmux-claude-hatch) by Takuya Matsuyama.*

![demo](assets/demo.gif)

## Features

- Global picker for your Claude Code sessions, with live status (`working` / `waiting` / `idle`) and live preview
  - Launches, shows or hides the agent for the current repo with `@cs_claude_key`, current directory with `@cs_claude_dir_key`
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

A code-spawn pane is identified by its pane options `@cs_kind` (`claude`, `float`) and `@cs_id` (a hash of the repo or directory path, or the parent session).
Hidden panes are parked in a background session `cs-store`, never attached: a single `cs-` entry hides it from session pickers like *sesh*.

## Prerequisites

- tmux >= 3.8 (floating panes), bash, macOS or Linux
- [fzf](https://github.com/junegunn/fzf) for the pickers
- [jq](https://jqlang.org/) and [Claude Code](https://claude.com/claude-code) >= 2.1.139 for the `claude` kind

## Installation

Add to your tmux config:

```tmux
set -g @cs_claude_key      'i'
set -g @cs_claude_dir_key  'I'
set -g @cs_claude_list_key 'u'
set -g @cs_float_key       'f'
set -g @cs_nvim_list_key   'e'

set -g @plugin 'alex-robert/tmux-code-spawn'   # tpm
# run-shell ~/clone/path/code_spawn.tmux       # or a manual clone
```

**No key is bound unless its option is set.**
Key options are read when the plugin loads: set them before tpm's `run` line, or before your `run-shell` line for a manual clone.

**`prefix + d` is rebound**: it hides a code-spawn pane, and detaches as usual anywhere else. Set `@cs_park_key` to move it to another key, or to `''` to keep tmux's own binding.

### Upgrading from the popup version

- Run `tmux kill-server`: the old version installed a `client-session-changed` hook that a config reload does not remove, and its `cs-claude-*` / `cs-float-*` sessions are not picked up
- `@cs_*_size_idx` and `@cs_script` are gone, so are the `size` and `window` commands: drop the bindings that used them, resize floats with the native bindings and the mouse, navigate windows with plain `previous-window` / `next-window`

## Usage

**kind** means what runs in the floating pane. Two kinds are implemented: `claude` and `float`.
Pickers have a third kind: `nvim`.

A code-spawn pane is either shown, floating in a window, or hidden (parked in `cs-store`). Hiding keeps the process running, and the pane comes back with its size and position (clamped to the window it is shown in). `ctrl-x` in a picker or `kill-pane` destroys it.

| Key                                       | Action                                                                    |
| ----------------------------------------- | ------------------------------------------------------------------------- |
| `@cs_<kind>_key`, not created yet         | Spawn it, floating in the current window                                  |
| `@cs_<kind>_key`, hidden                  | Show it in the current window                                             |
| `@cs_<kind>_key`, shown in this window    | Focus it and bring it to the front                                        |
| `@cs_<kind>_key`, shown in another window | Jump to that window                                                       |
| `@cs_<kind>_key`, focused on it           | Hide it                                                                   |
| `@cs_claude_dir_key`                      | Same as `@cs_claude_key`, keyed on the directory instead of the repo root |
| `@cs_<kind>_list_key`                     | Open the kind's picker (`claude`, `float`, `nvim`)                        |
| `prefix` + `d` (`@cs_park_key`)           | Hide the focused code-spawn pane, whatever its kind, detach anywhere else |

Floats stack: spawning or showing one, or picking one in a picker, puts it on top of the floats already shown. Cancelling a picker leaves them as they were.

Several clients on the same window all see a shown pane, and a pane has one place at a time: there is no per-client view like a popup had.

In a picker:

| Key      | Action                                                                        |
| -------- | ----------------------------------------------------------------------------- |
| `enter`  | Jump: a hidden pane is shown (smart jump), a shown one or any other pane is focused |
| `ctrl-x` | Kill the agent or the float (not available for nvim)                          |
| `ctrl-y` | Copy the location (e.g. `main:1.2`, or the pane id `%42` for a hidden pane) and close |

## Options and defaults

```tmux
set -g @cs_claude_key        ''         # keys, each bound only when set
set -g @cs_claude_dir_key    ''
set -g @cs_claude_list_key   ''
set -g @cs_float_key         ''
set -g @cs_float_list_key    ''
set -g @cs_nvim_list_key     ''
set -g @cs_park_key          'd'        # hide key, see above
set -g @cs_claude_command    'claude'   # command run in new agent panes
set -g @cs_claude_args       ''         # extra args, e.g. '--dangerously-skip-permissions'
set -g @cs_claude_sort       'status'   # agent order: 'status' or 'recent'
set -g @cs_claude_title      ''         # pane titles in @cs_title, see below
set -g @cs_float_title       ''
set -g @cs_claude_list_title ' claude ' # picker titles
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

### Customizing the pickers

`@cs_fzf_options` is passed straight to fzf. `$CS_PICKER` and `$CS_MODE` are exported for bindings that reload the list. A vim-style example:

```tmux
set -g @cs_fzf_options "\
  --prompt 'nav> ' \
  --bind 'j:down' \
  --bind 'k:up' \
  --bind 'q:abort' \
  --bind 'x:execute-silent(\$CS_PICKER --kill \$CS_MODE {2})+reload(sleep 0.3; \$CS_PICKER --list \$CS_MODE)' \
  --bind 'i:unbind(j,k,q,i,a,x)+change-prompt(filter> )' \
  --bind 'a:unbind(j,k,q,i,a,x)+change-prompt(filter> )' \
  --bind 'esc:rebind(j,k,q,i,a,x)+change-prompt(nav> )'"
```

## Differences from tmux-claude-hatch (why I forked)

- No bell (I personally use peon-ping)
- I've basically reused the smart jump and picker config, and put my custom float and nvim picker in a single place
- Agents keyed on the repo root, or the directory with `@cs_claude_dir_key`
- Floating panes instead of popups: no nested client, hidden agents parked in a background session

## License

[MIT](LICENSE).
Original work © Takuya Matsuyama.
