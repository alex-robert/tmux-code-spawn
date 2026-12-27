# tmux-code-spawn

A tmux plugin that spawns floating panes: code agents, pickers with smart jump, floating panes and running nvim instances.
Basically, a floating pane manager and switcher, to orchestrate your agentic developer workflow.

*Initially forked and heavily instpired by [tmux-claude-hatch](https://github.com/craftzdog/tmux-claude-hatch) by Takuya Matsuyama.*

![demo](assets/demo.gif)

## Features

- Global picker for coding agents, with live preview and live status for supported agents
- Smart spawn: set agent working directory in current/parent module (mono-repo), current/parent git repository or current directory
- Spawn chooser: list any agents of your choosing (shipped with `claude` and `vibe`), skip when only 1 is configured
- Smart jump: switches your client it's own session/window
- Spawn float terminal (*I used this feature before tmux shipped floating panes, I'll understand if it's considered useless*)
- Global pickers to retrieve your floating terminals and running nvim instance
- Quick kill an agent or a floating terminal from the picker
- Cascade panes: each new floating pane can be offset and resized, like an old Windows 9x screensaver

| Spawn chooser                               | Agent float                                   |
| ------------------------------------------- | --------------------------------------------- |
| ![spawn chooser](assets/spawn-chooser.png)  | ![agent float](assets/agent-float.png)        |
| **Agent picker**                            | **Float**                                     |
| ![agent picker](assets/agent-picker.png)    | ![float](assets/float.png)                    |
| **Nvim picker**                             | **Cascade**                                     |
| ![nvim picker](assets/nvim-picker.png)      | ![cascade](assets/cascade.png)                    |


## Prerequisites

- tmux >= 3.8
- [fzf](https://github.com/junegunn/fzf) for the pickers
- [jq](https://jqlang.org/) for agents status parsing

## Installation

```tmux
set -g @cs_agent_key      'i' # Toggle currently running agent or agent selector
set -g @cs_agent_list_key 'u' # Open global agent switcher
set -g @cs_float_key      'f' # Open scratch terminal pane switcher
set -g @cs_nvim_list_key  'e' # Open nvim switcher

set -g @plugin 'alex-robert/tmux-code-spawn'   # use tpm
# run-shell ~/clone/path/code_spawn.tmux       # or a manual clone
```

**CS doesn't bind any key by default**
With one execption for `prefix + d`. It's overidden in any code-spawn owned panes, it parks (hide) the current pane, and detaches as usual anywhere else. 
Set `@cs_park_key` to rebind it (doesn't touch your tmux dettach binding) 

## Usage

| Key             | Pane State                | Action                                                                      |
| --------------- | ------------------------- | --------------------------------------------------------------------------- |
| `@cs_agent_key` | not created yet           | open the agent picker                                                       |
| `@cs_float_key` | not created yet           | spawn a normal floating pane                                                |
| `@cs_<kind>_key`| hidden in current window  | show current agent/float                                                    |
| `@cs_<kind>_key`| shown in this window      | focus and bring to front                                                    |
| `@cs_<kind>_key`| shown in another window   | jump to window/session and show                                             |
| `@cs_<kind>_key`| focused                   | hide                                                                        |
| `@cs_<mode>_list_key`     |           | open the `<mode>` picker                                                          |
| `prefix` + `@cs_park_key` | focused   | hide the focused code-spawn pane  |

`<kind>` is either `agent` or `float`
`<mode>` is `agent`, `float` or `nvim`
`@cs_agent_key` looks for an agent of any kind keyed on the current directory, then on its repo root. 

In a picker :

| Key      | Action                                                                        |
| -------- | ----------------------------------------------------------------------------- |
| `enter`  | Smart Jump  |
| `ctrl-x` | Kill the agent or the float (does nothing for `nvim`). A loose agent, not spawned by the plugin, is killed by pid |
| `ctrl-n` | Only inside agent picker: open the spawn chooser                                     |

## Options and defaults

```tmux
set -g @cs_agents            'claude vibe' # agents in spawn chooser
set -g @cs_agent_key         ''            # keys, each bound only when set
set -g @cs_agent_list_key    ''
set -g @cs_module_markers    'package.json Cargo.toml go.mod pyproject.toml' 
set -g @cs_float_key         ''
set -g @cs_float_list_key    ''
set -g @cs_nvim_list_key     ''
set -g @cs_park_key          'd'           # Detach from an agent session
set -g @cs_<agent>_command   '<agent>'     # command that spawn a new agent pane
set -g @cs_<agent>_args      ''            # extra args, e.g. '--dangerously-skip-permissions'
set -g @cs_<agent>_title     ''            # pane titles in @cs_title
set -g @cs_<agent>_status    ''            # status helper (for unsupported/unmaintained agents)
set -g @cs_float_title       ''            # floating pane title
set -g @cs_agent_sort        'status'      # agent picker order: 'status' or 'recent'
set -g @cs_agent_list_title  ' agent '     # picker titles
set -g @cs_float_list_title  ' float '
set -g @cs_nvim_list_title   ' nvim '
set -g @cs_fzf_options       ''            # extra fzf options for every picker
set -g @cs_picker_cache      'on'          # paint the first frame from a cache
set -g @cs_cascade           ''            # cascading floats
set -g @cs_cascade_offset_x  2             # 
set -g @cs_cascade_offset_y  1             # 
set -g @cs_cascade_shrink_x  0             # 
set -g @cs_cascade_shrink_y  0             # 
```

The title goes in  pane option: `@cs_title`. 
To display it in your `pane-border-format`:

```tmux
set -g pane-border-format ' #{?#{@cs_title},#{@cs_title},#{pane_title}} '
```

**Make sure to set any options before tpm's `run` call, or before `run-shell` line for a clone**

## Customize

### Add an agent

- Add the agent name to `@cs_agents` list
- Add `@cs_<agent>_command` if the command !== agent name, eg: 

```tmux
set -g @cs_agents            'claude vibe gramm'
set -g @cs_gramm_command     'kilo'
```

- Add a status helper `@cs_<agent>_status` script:
Any executable printing a tab-separated line per live agent: 
tty \t pid \t status (`waiting`, `idle` or `busy`) \t seconds since last activity (or empty)

`claude` and `vibe` agents are shipped with the pluggin. I'll add some more down the road.

### Pickers options

`@cs_fzf_options` is passed straight to fzf. 
`$CS_PICKER` and `$CS_MODE` are exported for bindings that reload the list. 

**vim-style example:**

```tmux
set -g @cs_fzf_options "\
  --prompt 'nav> ' \
  --bind 'j:down' \
  --bind 'k:up' \
  --bind 'q:abort' \
  --bind 'x:execute-silent()+reload(sleep 0.3; \$CS_PICKER --list \$CS_MODE)' \
  --bind 'i:unbind(j,k,q,i,a,x)+change-prompt(filter> )' \
  --bind 'a:unbind(j,k,q,i,a,x)+change-prompt(filter> )' \
  --bind 'esc:rebind(j,k,q,i,a,x)+change-prompt(nav> )'"
```

## License

[MIT](LICENSE).
Original work © Takuya Matsuyama.
