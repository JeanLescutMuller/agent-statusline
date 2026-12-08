#!/bin/bash
# End-to-end tests for uninstall.sh, run against a temp $HOME so nothing ever
# touches the real machine. Covers: full removal of what install.sh deploys,
# and an unrecognized leftover file/dir is reported as an orphan instead of being
# silently removed or silently ignored.
set -uo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/harness.sh"

INSTALL="$REPO_ROOT/install.sh"
UNINSTALL="$REPO_ROOT/uninstall.sh"

run_install() {
    local home="$1"
    HOME="$home" bash "$INSTALL" >/dev/null 2>&1
}

run_uninstall() {
    local home="$1" err_file
    err_file="$(mktemp "${TMPDIR:-/tmp}/th-err.XXXXXX")"
    TH_OUT="$(HOME="$home" bash "$UNINSTALL" 2>"$err_file")"
    TH_STATUS=$?
    TH_ERR="$(cat "$err_file")"
    rm -f "$err_file"
}

section "uninstalling a fresh install removes everything it deployed"
th_home="$(mktemp -d "${TMPDIR:-/tmp}/agent-statusline-uninstallhome.XXXXXX")"
run_install "$th_home"
run_uninstall "$th_home"
assert_status "exits 0" 0 "$TH_STATUS"
assert_file_missing "Claude provider adapter removed" "$th_home/.claude/statusline-command.sh"
assert_file_missing "deployed shared lib removed" "$th_home/opt/agent-statusline/src"
assert_file_missing "runtime state removed" "$th_home/opt/agent-statusline/state"
assert_file_missing "the whole runtime dir is gone" \
    "$th_home/opt/agent-statusline"
assert_not_contains "no orphans reported on a clean install" "$TH_OUT" "orphan files/dirs under"
rm -rf "$th_home"

section "iTerm2's AutoLaunch link removed too, iTerm2's own folder kept"
th_home="$(mktemp -d "${TMPDIR:-/tmp}/agent-statusline-uninstallhome.XXXXXX")"
mkdir -p "$th_home/Library/Application Support/iTerm2/Scripts/AutoLaunch"
printf 'x\n' > "$th_home/Library/Application Support/iTerm2/Scripts/AutoLaunch/other.py"
run_install "$th_home"
assert_file_exists "installed: the AutoLaunch link" "$th_home/Library/Application Support/iTerm2/Scripts/AutoLaunch/agent-statusline.py"
run_uninstall "$th_home"
assert_status "exits 0" 0 "$TH_STATUS"
assert_eq "the AutoLaunch link removed" "" \
    "$(ls -A "$th_home/Library/Application Support/iTerm2/Scripts/AutoLaunch" | grep agent-statusline)"
assert_file_exists "another AutoLaunch script kept" "$th_home/Library/Application Support/iTerm2/Scripts/AutoLaunch/other.py"
assert_file_missing "the runtime dir is gone" "$th_home/opt/agent-statusline"
rm -rf "$th_home"

section "an unrecognized leftover is flagged as an orphan, not silently removed"
th_home="$(mktemp -d "${TMPDIR:-/tmp}/agent-statusline-uninstallhome.XXXXXX")"
run_install "$th_home"
mkdir -p "$th_home/opt/agent-statusline/mystery-dir"
printf 'unexplained\n' > "$th_home/opt/agent-statusline/mystery-dir/file.txt"
run_uninstall "$th_home"
assert_status "exits 0" 0 "$TH_STATUS"
assert_contains "reports the orphan" "$TH_OUT" "orphan files/dirs under"
assert_contains "names the orphaned path" "$TH_OUT" "mystery-dir"
assert_file_exists "the orphan itself is left untouched" "$th_home/opt/agent-statusline/mystery-dir/file.txt"
rm -rf "$th_home"

section "a known target that can't be cleared (a live render) is listed, not hidden"
th_home="$(mktemp -d "${TMPDIR:-/tmp}/agent-statusline-uninstallhome.XXXXXX")"
run_install "$th_home"
stuck_dir="$th_home/opt/agent-statusline/state/git/cwd/stuck"
mkdir -p "$stuck_dir"
printf 'x\n' > "$stuck_dir/status"
chmod 555 "$stuck_dir"
run_uninstall "$th_home"
chmod 755 "$stuck_dir"
assert_status "exits 0" 0 "$TH_STATUS"
assert_contains "lists the leftover state" "$TH_OUT" "/state"
rm -rf "$th_home"

section "uninstalling an already-clean machine is a harmless no-op"
th_home="$(mktemp -d "${TMPDIR:-/tmp}/agent-statusline-uninstallhome.XXXXXX")"
run_uninstall "$th_home"
assert_status "exits 0" 0 "$TH_STATUS"
rm -rf "$th_home"

harness_summary
