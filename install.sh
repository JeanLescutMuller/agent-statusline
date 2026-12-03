#!/bin/bash
# Idempotent installer for agent-statusline on a bare machine. No migration
# logic on purpose: across a layout change, run uninstall.sh first.
#
# Deploys the shared cache/format library and the Claude/Codex provider
# adapters, and - when Codex is installed - builds the status-line-command
# patch and checks ~/.codex/config.toml's [tui] status-line keys.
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
for f in "$SCRIPT_DIR"/src/statusline/*.sh "$SCRIPT_DIR"/src/statusline/account_weights; do
    _deploy "$f" "$LIB_DIR/$(basename "$f")"
done

# ~/.claude and ~/.codex hold only a symlink back into ~/opt, never a copy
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
_deploy "$SCRIPT_DIR/providers/codex-statusline-command.sh" "$RUNTIME/providers/codex-statusline-command.sh"
# tmux's footer, run by my-setup's tmux.conf (no link: tmux calls it in ~/opt)
_deploy "$SCRIPT_DIR/providers/tmux-footer-command.sh" "$RUNTIME/providers/tmux-footer-command.sh"
_link "$RUNTIME/providers/claude-statusline-command.sh" "$HOME/.claude/statusline-command.sh"
_link "$RUNTIME/providers/codex-statusline-command.sh" "$HOME/.codex/statusline-command.sh"

step "skills"
# Each skills/<name>/ is copied read-only to ~/opt/agent-statusline/skills/ and
# linked from ~/.claude/skills/ and ~/.agents/skills/: edit it here, then re-run
# install.sh. A real folder at the link path is replaced only if identical (ignoring *.bak).
OPT_SKILLS="$HOME/opt/agent-statusline/skills"
mkdir -p "$OPT_SKILLS"
for dst in "$OPT_SKILLS"/*/; do      # a skill gone from the repo: its link and copy go too
    [ -d "$dst" ] || continue
    dst="${dst%/}"; name=$(basename "$dst")
    [ -d "$SCRIPT_DIR/skills/$name" ] && continue
    for link in "$HOME/.claude/skills/$name" "$HOME/.agents/skills/$name"; do
        [ -L "$link" ] && [ "$(readlink "$link")" = "$dst" ] && rm "$link"
    done
    chmod -R u+w "$dst" && rm -r "$dst" && installed "removed old skill $name"
done
for src in "$SCRIPT_DIR"/skills/*/; do
    src="${src%/}"; name=$(basename "$src"); dst="$OPT_SKILLS/$name"
    [ -d "$dst" ] && chmod -R u+w "$dst" && rm -r "$dst"
    cp -R "$src" "$dst" && chmod -R a-w "$dst"
    for home in "$HOME/.claude/skills" "$HOME/.agents/skills"; do
        link="$home/$name"
        if [ -d "$link" ] && [ ! -L "$link" ]; then
            if ! diff -rq -x '*.bak' "$link" "$src" >/dev/null 2>&1; then
                fail "$link is a real folder that differs from $src - kept, not linked"
                continue
            fi
            rm -r "$link"
        fi
        if [ -L "$link" ] && [ "$(readlink "$link")" = "$dst" ]; then
            ok "$link"
            continue
        fi
        mkdir -p "$home"
        ln -sfn "$dst" "$link"
        installed "$link -> $dst"
    done
done

step "codex status-line patch"
# Never built here, never automatically (the user, 2026-11-19: a build took ~19 GB of the Mac's 16 GB): only when the
# user asks for it, by hand: bash codex-patch/install-codex-statusline-patch.sh
if command -v codex >/dev/null 2>&1; then
    skip "Codex status-line patch (never built by install.sh: only when the user asks, bash $SCRIPT_DIR/codex-patch/install-codex-statusline-patch.sh)"
else
    skip "Codex status-line patch (Codex not installed)"
fi

step "codex config"
# Checked, not edited: ~/.codex/config.toml is yours. The patched binary runs
# ~/.codex/statusline-command.sh once [tui] selects the "custom" item.
CONFIG="$HOME/.codex/config.toml"
if ! command -v codex >/dev/null 2>&1; then
    skip "Codex status line (Codex not installed)"
elif python3 - "$CONFIG" <<'EOF'
import re, sys
# tomllib exists from Python 3.11 only: the system Python of a macOS job (3.9) has none, so without it read the [tui] table by hand.
try:
    import tomllib
except ImportError:
    tomllib = None
try:
    if tomllib:
        d_tui = tomllib.load(open(sys.argv[1], "rb")).get("tui", {})
        ok = d_tui.get("status_line") == ["custom"] and d_tui.get("status_line_use_colors") is True
    else:
        tui = re.search(r"(?ms)^\[tui\]\s*$(.*?)(?=^\[|\Z)", open(sys.argv[1]).read())
        body = tui.group(1) if tui else ""
        ok = bool(re.search(r'(?m)^\s*status_line\s*=\s*\[\s*"custom"\s*\]\s*(#.*)?$', body)
                  and re.search(r"(?m)^\s*status_line_use_colors\s*=\s*true\s*(#.*)?$", body))
except (OSError, ValueError):
    sys.exit(1)
sys.exit(0 if ok else 1)
EOF
then
    ok "status line"
else
    fail "add to $CONFIG under [tui]: status_line = [\"custom\"] and status_line_use_colors = true"
fi

echo ""
