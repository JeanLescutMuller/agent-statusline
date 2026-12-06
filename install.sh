#!/bin/bash
# Idempotent installer for agent-statusline on a bare machine. No migration
# logic on purpose: across a layout change, run uninstall.sh first.
#
# Deploys the shared cache/format library, the Claude status line (linked
# from ~/.claude) and the tmux footer.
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

echo ""
