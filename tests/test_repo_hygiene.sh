#!/bin/bash
# Repo-wide checks that don't belong to any one file: every script parses,
# shellcheck passes where available, and only the providers named in
# AGENTS.md's "Cross-project dependencies" know agent-tracker.
set -uo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/harness.sh"

section "every shell script parses (bash -n)"
while IFS= read -r -d '' f; do
    rel="${f#"$REPO_ROOT"/}"
    th_run bash -n "$f"
    assert_status "$rel has valid syntax" 0 "$TH_STATUS"
done < <(find "$REPO_ROOT" -name '*.sh' -not -path '*/.git/*' -print0)

section "shellcheck (if available)"
if command -v shellcheck >/dev/null 2>&1; then
    while IFS= read -r -d '' f; do
        rel="${f#"$REPO_ROOT"/}"
        th_run shellcheck -x "$f"
        assert_status "$rel passes shellcheck" 0 "$TH_STATUS"
    done < <(find "$REPO_ROOT" -name '*.sh' -not -path '*/.git/*' -not -path '*/tests/*' -print0)
else
    section "  (skipped: shellcheck not installed)"
fi

section "boundary with agent-tracker: the tmux footer, and the Claude status line's account label (accounts.json only)"
# README.md's "agent-tracker": the tmux footer reads its quota files; the
# Claude status line reads accounts.json for the session's account (2026-12-04);
# nothing else here knows the tracker exists, and no script calls it (the
# statusLine chain is my-setup's).
# Comment lines are ignored.
tracker_refs="$(grep -rn 'agent-tracker\|AGENT_TRACKER\|agent-usage-tracker\|AGENT_USAGE_TRACKER' "$REPO_ROOT/src" "$REPO_ROOT/providers" \
    "$REPO_ROOT/install.sh" "$REPO_ROOT/uninstall.sh" 2>/dev/null \
    | grep -v -e '^[^:]*:[0-9]*: *#' -e '^[^:]*/providers/tmux-footer-command.sh:' \
        -e '^[^:]*/providers/claude-statusline-command.sh:[0-9]*:accounts_json="${AGENT_TRACKER_HOME:-$HOME/opt/agent-tracker}/data/claude/accounts.json"$' || true)"
assert_eq "no other code references agent-tracker" "" "$tracker_refs"
old_refs="$(grep -rn 'agent-usage-tracker\|AGENT_USAGE_TRACKER\|statusline_payload_reader\|heartbeat' "$REPO_ROOT/src" "$REPO_ROOT/providers" \
    2>/dev/null || true)"
assert_eq "no code calls the old tracker reader or keeps a heartbeat" "" "$old_refs"

harness_summary
