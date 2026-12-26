# Regenerates the README demo gif and screenshots, with real claude and vibe agents.
# Needs the demo repos: git clone --depth 1 junegunn/fzf, charmbracelet/vhs, craftzdog/tmux-claude-hatch
# and this repo into ~/Forge/demo. Run from the repo root, outside tmux: env -u TMUX vhs assets/demo.tape

Output assets/demo.gif
Require tmux
Require claude
Require vibe
Require nvim

Set Shell zsh
Set FontFamily "MesloLGL Nerd Font Mono"
Set FontSize 18
Set Width 1600
Set Height 1000
Set Padding 12
Set Margin 24
Set MarginFill "#1e1d1c"
Set WindowBar Colorful
Set BorderRadius 8
Set TypingSpeed 40ms
Set Theme { "name": "rr", "black": "#32302e", "red": "#d47a70", "green": "#93ab8f", "yellow": "#bda876", "blue": "#6d94ad", "magenta": "#a290a5", "cyan": "#79a3a0", "white": "#afafa8", "brightBlack": "#6e6c68", "brightRed": "#d47a70", "brightGreen": "#93ab8f", "brightYellow": "#d0bd8e", "brightBlue": "#86a9c1", "brightMagenta": "#b6a6b9", "brightCyan": "#90b8b5", "brightWhite": "#d2d5cd", "background": "#282726", "foreground": "#afafa8", "selection": "#3c3a37", "cursor": "#c9ccc4" }

Hide
Type "T='command tmux -L demo'; D=~/Forge/demo; eval $T kill-server 2>/dev/null; eval $T -f assets/demo.tmux.conf new -d -s dev -c $D/fzf nvim src/core.go"
Enter
Type "eval $T new-window -c $D/vhs nvim main.go; eval $T new-window -c $D/tmux-claude-hatch nvim README.md; eval $T new-window -c $D/tmux-code-spawn nvim scripts/cs.sh"
Enter
Type "eval $T attach -t dev:2"
Enter
Sleep 2s

# vhs: an idle claude
Ctrl+A
Type "i"
Sleep 1s
Enter
Wait+Screen@30s /INSERT/
Sleep 1s
Type "In two sentences, what does this repo do?"
Enter
Sleep 20s
Ctrl+A
Type "i"
Ctrl+L

# tmux-claude-hatch: an idle vibe
Ctrl+A
Type "i"
Sleep 1s
Down
Enter
Wait+Screen@30s /sessions/
Sleep 1s
Type "In two sentences, what does this repo do?"
Enter
Sleep 20s
Ctrl+A
Type "i"
Ctrl+L

# tmux-code-spawn: a claude still working when the picker opens
Ctrl+A
Type "i"
Sleep 1s
Enter
Wait+Screen@30s /INSERT/
Sleep 1s
Type "Without using any tool, write a long and detailed essay on terminal multiplexers"
Enter
Sleep 2s
Ctrl+A
Type "i"
Ctrl+L
Sleep 1s
Show

# fzf: spawn chooser -> claude, left waiting on an approval
Sleep 1s
Ctrl+A
Type "i"
Sleep 1.5s
Screenshot assets/spawn-chooser.png
Enter
Wait+Screen@30s /INSERT/
Sleep 1s
Type "Run the Go unit tests for src/algo and tell me if anything fails"
Enter
Wait+Screen@90s /Do you want to proceed/
Sleep 1.5s
Screenshot assets/agent-float.png
Ctrl+A
Type "i"
Sleep 1s

# agent picker -> smart jump to vibe
Ctrl+A
Type "u"
Sleep 3s
Screenshot assets/agent-picker.png
Type@150ms "hatch"
Sleep 1s
Enter
Sleep 2s
Ctrl+A
Type "i"
Sleep 1s

# float
Ctrl+A
Type "f"
Sleep 1.5s
# the shell greeting is a random quote
Hide
Type "clear"
Enter
Sleep 500ms
Show
Type "ls -la"
Enter
Sleep 1.5s
Screenshot assets/float.png
Ctrl+A
Type "f"
Sleep 1s

# nvim picker -> jump to vhs
Ctrl+A
Type "e"
Sleep 2s
Screenshot assets/nvim-picker.png
Type@150ms "vhs"
Sleep 1s
Enter
Sleep 2s
