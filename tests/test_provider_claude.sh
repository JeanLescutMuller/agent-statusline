#!/bin/bash
# End-to-end tests for providers/claude-statusline-command.sh, following the
# README's "Offline testing" recipe: STATUSLINE_RUNTIME_DIR/STATUSLINE_LIB_DIR
# point at an isolated temp runtime, and a captured payload is piped in.
#
# HOME is also overridden per call: statusline_read_static falls back to
# $HOME/opt/my-setup/bin/get_host_color - pointing HOME at an empty
# temp dir makes that miss deterministic instead of quietly depending on
# what's installed on the machine running the suite.
#
# agent-tracker is never the real one: AGENT_TRACKER_HOME points at an empty
# temp dir (tracker absent) or at one holding a hand-written
# data/claude/quota_latest.<name>.json - this suite tests this repo's side of the
# contract only.
set -uo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/harness.sh"

PROVIDER="$REPO_ROOT/providers/claude-statusline-command.sh"
FIXTURES="$TESTS_DIR/fixtures"

th_tmp_runtime
# Not the caller's account: a test run from a session on account b would read b's quota file.
unset CLAUDE_ACCOUNT CLAUDE_CONFIG_DIR
TH_HOME="$(mktemp -d "$TH_TMP/home.XXXXXX")"
TH_HOME="$(cd "$TH_HOME" && pwd -P)"
export AGENT_TRACKER_HOME="$TH_TMP/no-tracker"

run_claude() {
    local payload_file="$1" cwd="$2" err_file
    err_file="$(mktemp "${TMPDIR:-/tmp}/th-err.XXXXXX")"
    TH_OUT="$(sed "s#__CWD__#$cwd#" "$payload_file" | HOME="$TH_HOME" bash "$PROVIDER" 2>"$err_file")"
    TH_STATUS=$?
    TH_ERR="$(cat "$err_file")"
    rm -f "$err_file"
}

git_repo="$TH_HOME/proj"
mkdir -p "$git_repo"
git -C "$git_repo" init --quiet --initial-branch=main
git -C "$git_repo" config user.email test@example.com
git -C "$git_repo" config user.name Test
printf 'x\n' > "$git_repo/file.txt"
git -C "$git_repo" add file.txt
git -C "$git_repo" commit --quiet -m initial

plain_dir="$TH_HOME/plain"
mkdir -p "$plain_dir"

section "full payload in a git repo"
run_claude "$FIXTURES/claude-payload.json" "$git_repo"
assert_status "exits 0" 0 "$TH_STATUS"
line_count="$(printf '%s\n' "$TH_OUT" | wc -l | tr -d ' ')"
assert_eq "renders exactly two lines" "2" "$line_count"
line1="$(printf '%s\n' "$TH_OUT" | sed -n 1p)"
line2="$(printf '%s\n' "$TH_OUT" | sed -n 2p)"
assert_contains "line 1 shows the account label in bold, upper case" "$line1" $'\033[1m[A]'
assert_contains "line 1 shows model + effort" "$line1" "Opus (high)"
assert_contains "line 1 shows the host, two spaces after its emoji" "$line1" "🖥️  "
assert_contains "line 1 collapses the cwd under HOME to ~, after a colon" "$line1" ":~/proj"
assert_contains "line 2 shows the context percentage" "$line2" "42%"
assert_contains "line 2 shows the first 8 characters of the session id" "$line2" "🆔 session-"
assert_not_contains "...not the whole id" "$line2" "abc123"
assert_contains "line 2 shows the git branch" "$line2" "🌿 main"
assert_not_contains "no quota on the status line (the tmux footer shows it)" "$TH_OUT" "5h"
assert_not_contains "...no resets" "$TH_OUT" "Resets"
assert_not_contains "...no memory" "$TH_OUT" "💾"

section "the context bar is colored by how full it is: green < 40%, yellow 40-89%, red >= 90%"
for case in "10 32" "42 33" "95 31"; do
    set -- $case
    jq --argjson p "$1" '.context_window.used_percentage = $p' "$FIXTURES/claude-payload.json" > "$TH_TMP/payload-ctx.json"
    run_claude "$TH_TMP/payload-ctx.json" "$plain_dir"
    assert_contains "$1% is drawn in color $2" "$(printf '%s\n' "$TH_OUT" | sed -n 2p)" $'\033['"$2m$1%"
done

section "full payload outside a git repo"
run_claude "$FIXTURES/claude-payload.json" "$plain_dir"
assert_not_contains "no git segment when cwd isn't a repo" "$TH_OUT" "🌿"
assert_contains "cwd is still shown and collapsed" "$TH_OUT" "~/plain"

section "minimal payload (nulls/missing fields), nothing cached anywhere"
STATUSLINE_RUNTIME_DIR="$(mktemp -d "$TH_TMP/runtime-min.XXXXXX")"
run_claude "$FIXTURES/claude-payload-minimal.json" "$plain_dir"
assert_status "exits 0" 0 "$TH_STATUS"
assert_contains "model defaults to Claude" "$TH_OUT" " Claude"
assert_contains "context defaults to 0%" "$TH_OUT" "0%"
assert_eq "no error" "" "$TH_ERR"
assert_file_missing "nothing is created under the tracker's directory" "$AGENT_TRACKER_HOME"

future=$(( $(date '+%s') + 3 * 3600 ))
future_week=$(( $(date '+%s') + 3 * 86400 ))
quota() { # name five_pct week_pct
    mkdir -p "$AGENT_TRACKER_HOME/data/claude"
    printf '%s\n' "{\"ts\":1,\"five_hour\":{\"used_percentage\":$2,\"resets_at\":$future},\"seven_day\":{\"used_percentage\":$3,\"resets_at\":$future_week}}" \
        > "$AGENT_TRACKER_HOME/data/claude/quota_latest.$1.json"
}
line1_of() { printf '%s\n' "$TH_OUT" | sed -n 1p; }

section "the account label: CLAUDE_ACCOUNT, else the account with the most room left (agent-tracker's files), else a"
AGENT_TRACKER_HOME="$TH_TMP/tracker"
quota a 61 72
quota b 9 33
before="$(cat "$AGENT_TRACKER_HOME/data/claude/quota_latest.a.json")"
CLAUDE_ACCOUNT=b run_claude "$FIXTURES/claude-payload.json" "$plain_dir"
assert_contains "CLAUDE_ACCOUNT=b: [B]" "$(line1_of)" "[B]"
run_claude "$FIXTURES/claude-payload.json" "$plain_dir"
assert_contains "no CLAUDE_ACCOUNT: the most room (b: 67% left, a: 28%): [B]" "$(line1_of)" "[B]"
CLAUDE_ACCOUNT='../x' run_claude "$FIXTURES/claude-payload.json" "$plain_dir"
assert_contains "a hostile CLAUDE_ACCOUNT falls back to the most room: [B]" "$(line1_of)" "[B]"
assert_eq "the tracker's file is only read, never written" "$before" "$(cat "$AGENT_TRACKER_HOME/data/claude/quota_latest.a.json")"
printf 'not json {\n' > "$AGENT_TRACKER_HOME/data/claude/quota_latest.b.json"
run_claude "$FIXTURES/claude-payload.json" "$plain_dir"
assert_contains "a broken file is skipped: [A]" "$(line1_of)" "[A]"
assert_eq "no jq error leaks" "" "$TH_ERR"

harness_summary
