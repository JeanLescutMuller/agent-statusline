#!/bin/bash
# End-to-end tests for install.sh, run against a temp $HOME so nothing ever
# touches the real machine.
set -uo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/harness.sh"

INSTALL="$REPO_ROOT/install.sh"

run_install() {
    local home="$1" err_file
    err_file="$(mktemp "${TMPDIR:-/tmp}/th-err.XXXXXX")"
    TH_OUT="$(HOME="$home" bash "$INSTALL" 2>"$err_file")"
    TH_STATUS=$?
    TH_ERR="$(cat "$err_file")"
    rm -f "$err_file"
}

section "deploys the shared lib, the Claude status line and the tmux footer"
th_home="$(mktemp -d "${TMPDIR:-/tmp}/agent-statusline-installhome.XXXXXX")"
run_install "$th_home"
assert_status "exits 0" 0 "$TH_STATUS"
assert_file_exists "lib deployed under ~/opt/agent-statusline" "$th_home/opt/agent-statusline/src/statusline/cache.sh"
assert_eq "Claude adapter is a symlink into the runtime copy, not a real file" \
    "$th_home/opt/agent-statusline/providers/claude-statusline-command.sh" "$(readlink "$th_home/.claude/statusline-command.sh")"
assert_file_exists "tmux footer deployed under ~/opt/agent-statusline" \
    "$th_home/opt/agent-statusline/providers/tmux-footer-command.sh"
diff -q "$REPO_ROOT/providers/claude-statusline-command.sh" "$th_home/.claude/statusline-command.sh" >/dev/null
assert_status "the symlink resolves to the current provider" 0 $?
assert_file_missing "nothing of agent-tracker's is deployed" "$th_home/opt/agent-tracker"
assert_file_missing "no LaunchAgent at all" "$th_home/Library/LaunchAgents"
assert_file_missing "~/.claude/settings.json is not touched" "$th_home/.claude/settings.json"
diff -q "$REPO_ROOT/src/statusline/cache.sh" "$th_home/opt/agent-statusline/src/statusline/cache.sh" >/dev/null
assert_status "deployed lib matches the repo source" 0 $?

assert_file_missing "no iTerm2 on this machine: no tiles deployed" "$th_home/opt/agent-statusline/providers/iterm2_statusbar.py"

section "iTerm2 present (its folder exists): its status bar tiles linked from Scripts/AutoLaunch"
mkdir -p "$th_home/Library/Application Support/iTerm2"
run_install "$th_home"
assert_status "exits 0" 0 "$TH_STATUS"
assert_eq "AutoLaunch holds a symlink to the runtime copy" "$th_home/opt/agent-statusline/providers/iterm2_statusbar.py" \
    "$(readlink "$th_home/Library/Application Support/iTerm2/Scripts/AutoLaunch/agent-statusline.py")"
diff -q "$REPO_ROOT/providers/iterm2_statusbar.py" "$th_home/Library/Application Support/iTerm2/Scripts/AutoLaunch/agent-statusline.py" >/dev/null
assert_status "the link resolves to the current script" 0 $?

section "idempotent re-run: second run reports 'ok', not '[+]', for unchanged files"
run_install "$th_home"
assert_status "exits 0" 0 "$TH_STATUS"
assert_not_contains "no file gets re-installed on an unchanged re-run" "$TH_OUT" "[+]"
rm -rf "$th_home"

section "a stale real file at the adapter path is replaced by the symlink"
th_home="$(mktemp -d "${TMPDIR:-/tmp}/agent-statusline-installhome.XXXXXX")"
mkdir -p "$th_home/.claude"
printf 'stale copy\n' > "$th_home/.claude/statusline-command.sh"
run_install "$th_home"
assert_eq "now a symlink" "$th_home/opt/agent-statusline/providers/claude-statusline-command.sh" \
    "$(readlink "$th_home/.claude/statusline-command.sh")"
rm -rf "$th_home"

harness_summary
