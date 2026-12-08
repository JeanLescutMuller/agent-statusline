#!/bin/bash
# Idempotent installer for agent-statusline on a bare machine. No migration
# logic on purpose: across a layout change, run uninstall.sh first.
#
# Deploys the shared cache/format library, the Claude status line (linked
# from ~/.claude), the tmux footer and, where iTerm2 is (a Mac), its status bar
# tiles (linked from iTerm2's Scripts/AutoLaunch).
#
# Optional, not deployed here: agent-tracker (README.md's
# "agent-tracker") and my-setup's get_host_color (falls back to a
# default color).
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
source "$SCRIPT_DIR/utils.sh"

RUNTIME="$HOME/opt/agent-statusline"
LIB_DIR="$RUNTIME/src/statusline"

echo -e "${GREEN}========================================${NC}"
echo -e "${GREEN} agent-statusline install${NC}"
echo -e "${GREEN}========================================${NC}"

_deploy() {
    local src="$1" target="$2"
    mkdir -p "$(dirname "$target")"
    if [ -f "$target" ] && diff -q "$src" "$target" >/dev/null 2>&1; then
        ok "$(basename "$target")"
        return
    fi
    cp "$src" "$target"
    chmod +x "$target" 2>/dev/null || true
    installed "$(basename "$target")"
}

step "shared cache library"
mkdir -p "$LIB_DIR"
for f in "$SCRIPT_DIR"/src/statusline/*.sh; do
    _deploy "$f" "$LIB_DIR/$(basename "$f")"
done

# ~/.claude holds only a symlink back into ~/opt, never a copy
# that can go stale.
_link() {
    local real="$1" link="$2"
    mkdir -p "$(dirname "$link")"
    if [ -L "$link" ] && [ "$(readlink "$link")" = "$real" ]; then
        ok "$link -> $real"
        return
    fi
    ln -sfn "$real" "$link"
    installed "$link -> $real"
}

step "provider adapters"
_deploy "$SCRIPT_DIR/providers/claude-statusline-command.sh" "$RUNTIME/providers/claude-statusline-command.sh"
# tmux's footer, run by my-setup's tmux.conf (no link: tmux calls it in ~/opt)
_deploy "$SCRIPT_DIR/providers/tmux-footer-command.sh" "$RUNTIME/providers/tmux-footer-command.sh"
_link "$RUNTIME/providers/claude-statusline-command.sh" "$HOME/.claude/statusline-command.sh"

# iTerm2's status bar tiles (providers/iterm2_statusbar.py): only where iTerm2 has run (its folder exists), so
# nowhere but a Mac. iTerm2 starts every script of Scripts/AutoLaunch at its own start.
ITERM2_DIR="$HOME/Library/Application Support/iTerm2"
if [ -d "$ITERM2_DIR" ]; then
    step "iTerm2 status bar tiles"
    _deploy "$SCRIPT_DIR/providers/iterm2_statusbar.py" "$RUNTIME/providers/iterm2_statusbar.py"
    _link "$RUNTIME/providers/iterm2_statusbar.py" "$ITERM2_DIR/Scripts/AutoLaunch/agent-statusline.py"
fi

echo ""
