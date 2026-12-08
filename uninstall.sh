#!/bin/bash
# Removes everything install.sh deploys: the provider symlinks in ~/.claude and
# iTerm2's Scripts/AutoLaunch, and the code/cache/lock state under
# ~/opt/agent-statusline. Run it before
# re-installing across a layout change (install.sh carries no migration logic).
# Never touches agent-tracker. Anything else left over is listed as an orphan
# to check by hand, never deleted.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
source "$SCRIPT_DIR/utils.sh"

RUNTIME="$HOME/opt/agent-statusline"

echo -e "${GREEN}========================================${NC}"
echo -e "${GREEN} agent-statusline uninstall${NC}"
echo -e "${GREEN}========================================${NC}"

step "provider adapters"
target="$HOME/.claude/statusline-command.sh"
# -L too: a symlink into the runtime tree (what install.sh deploys) is
# removed even if its target is already gone.
if [ -L "$target" ] || [ -f "$target" ]; then
    rm -f "$target"
    installed "removed $target"
else
    ok "$target already absent"
fi

step "iTerm2 status bar tiles"
target="$HOME/Library/Application Support/iTerm2/Scripts/AutoLaunch/agent-statusline.py"
if [ -L "$target" ] || [ -f "$target" ]; then
    rm -f "$target"
    installed "removed $target (iTerm2 stops the tiles at its next start, or Scripts > Manage > Console)"
else
    ok "$target already absent"
fi

step "runtime tree ($RUNTIME)"
if [ -d "$RUNTIME" ]; then
    # A live render in another session can recreate state/ meanwhile; one
    # retry clears that in practice.
    for target in src providers state locks; do
        rm -rf "$RUNTIME/$target" 2>/dev/null || { sleep 0.5; rm -rf "$RUNTIME/$target"; }
    done
    installed "removed deployed code and cache/lock state"
    orphans="$(find "$RUNTIME" -mindepth 1 -maxdepth 1 2>/dev/null)"
    if [ -n "$orphans" ]; then
        fail "orphan files/dirs under $RUNTIME - not recognized by this script, check by hand:"
        printf '%s\n' "$orphans" | sed 's/^/      /'
    else
        rmdir "$RUNTIME" 2>/dev/null || true
        ok "no orphans found"
    fi
else
    ok "$RUNTIME already absent"
fi

echo ""
