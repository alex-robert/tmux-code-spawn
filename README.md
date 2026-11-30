# tmux-code-spawn

A tmux plugin that spawns popups per session: code agent per repository or per directory, float terminal, and fzf pickers to jump between agents, floats and running nvim instances.
Basically, a floating session manager and switcher, to orchestrate your modern agentic developer workflow.

*Forked from [tmux-claude-hatch](https://github.com/craftzdog/tmux-claude-hatch) by Takuya Matsuyama.*

![demo](assets/demo.gif)

## Features

- Global picker for your Claude Code sessions, with live status (`working` / `waiting` / `idle`) and live preview
  - Launches or reattaches the agent for the current repo with `@cs_claude_key`, current directory with `@cs_claude_dir_key`
  - Smart jump: selecting an agent switches your client to the window it was launched from, then resumes it in a popup over it.
- Global picker to retrieve your throw-away floating terminals
  - Same smart jump mechanics as agent picker
- A picker to switch to any running nvim instance
  - Smart jump again (but no popup involved here)
- Quick kill an agent or a float from the picker with `ctrl+x`
- Resize cycle (60/80/95%) for all kinds of popup sessions (agents, floats)
- Handle window navigation gracefully: using your next / previous window keybinds closes the popup and moves the outer window.

| Agent popup                                 | Agent picker                                  |
| ------------------------------------------- | --------------------------------------------- |
| ![agent popup](assets/agent-popup.png)      | ![agent picker](assets/claude-picker.png)     |
| **Float**                                   | **Nvim picker**                               |
| ![float](assets/float.png)                  | ![nvim picker](assets/nvim-picker.png)        |

Popup sessions are named `cs-<kind>-<id>` (`cs-claude-<hash>`, `cs-float-<parent session>`), so a single `cs-` entry hides them from session pickers like *sesh*.

## Prerequisites

- tmux >= 3.2, bash, macOS or Linux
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

### Resize and window navigation

These are not bound by the plugin, wire them yourself through `@cs_script` (the `-n` ones override vim-tmux-navigator style bindings):

```tmux
bind -r j if-shell -F '#{m:cs-*,#S}' \
  "run-shell \"#{@cs_script} size smaller '#{q:client_name}'\"" \
  "resize-pane -D 2"
bind -r k if-shell -F '#{m:cs-*,#S}' \
  "run-shell \"#{@cs_script} size bigger '#{q:client_name}'\"" \
  "resize-pane -U 2"
bind -n C-h if -F '#{m:cs-*,#S}' "run-shell \"#{@cs_script} window previous '#{q:client_name}'\"" previous-window
bind -n C-l if -F '#{m:cs-*,#S}' "run-shell \"#{@cs_script} window next '#{q:client_name}'\"" next-window
```

## Usage

**kind** means what runs in the popup. Two kinds of sessions are implemented: `claude` and `float`.
Pickers have a third kind: `nvim`.

| Key                                      | Action                                                 |
| ---------------------------------------- | ------------------------------------------------------ |
| `@cs_<kind>_key`, regular pane           | Spawn the kind popup                                   |
| `@cs_<kind>_key`, inside same kind popup | Close the popup and open the kind's picker             |
| `@cs_<kind>_key`, other kind popup       | Close it and spawn the kind on the outer client        |
| `@cs_claude_dir_key`                     | Same as `@cs_claude_key`, keyed on the directory instead of the repo root |
| `@cs_<kind>_list_key`                    | Open the kind's picker (`claude`, `float`, `nvim`)     |
| `prefix` + `d`                           | Detach: close the popup, what runs inside keeps running |

In a picker:

| Key      | Action                                                                        |
| -------- | ----------------------------------------------------------------------------- |
| `enter`  | Jump: a pane in a popup session reopens that popup, any other pane is focused |
| `ctrl-x` | Kill the agent or the float (not available for nvim)                          |
| `ctrl-y` | Copy the location (e.g. `cs-claude-88074b0e:0.0`) and close                   |

## Options and defaults

```tmux
set -g @cs_claude_key        ''         # keys, each bound only when set
set -g @cs_claude_dir_key    ''
set -g @cs_claude_list_key   ''
set -g @cs_float_key         ''
set -g @cs_float_list_key    ''
set -g @cs_nvim_list_key     ''
set -g @cs_claude_command    'claude'   # command run in new agent sessions
set -g @cs_claude_args       ''         # extra args, e.g. '--dangerously-skip-permissions'
set -g @cs_claude_sort       'status'   # agent order: 'status' or 'recent'
set -g @cs_claude_title      ''         # popup titles, empty for none
set -g @cs_float_title       ''
set -g @cs_claude_list_title ' claude ' # picker titles
set -g @cs_float_list_title  ' float '
set -g @cs_nvim_list_title   ' nvim '
set -g @cs_claude_size_idx   '1'        # size per kind in the 60/80/95% cycle
set -g @cs_float_size_idx    '1'
set -g @cs_nvim_size_idx     '1'
set -g @cs_fzf_options       ''         # extra fzf options for every picker
set -g @cs_picker_cache      'on'       # paint the first frame from a cache
```

Popups use the global `popup-border-lines` style.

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
- Popup resize and window navigation

## License

[MIT](LICENSE).
Original work © Takuya Matsuyama.
