#!/bin/bash
# Tests for providers/tmux-footer-command.sh on hand-written inputs: resource-guard's state/now.tsv
# (RESOURCE_GUARD_DIR), agent-tracker's quota_latest.<name>.json and quota_rules.json (AGENT_TRACKER_HOME).
# The machine name is fixed (JR_MACHINE_NAME) and its colour pre-cached, so nothing depends on the machine running the suite.
set -uo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/harness.sh"

PROVIDER="$REPO_ROOT/providers/tmux-footer-command.sh"
th_tmp_runtime
export HOME="$TH_TMP/home" JR_MACHINE_NAME=TestBox RESOURCE_GUARD_DIR="$TH_TMP/rg" AGENT_TRACKER_HOME="$TH_TMP/tracker"
mkdir -p "$HOME" "$RESOURCE_GUARD_DIR/state" "$AGENT_TRACKER_HOME/data/claude" "$STATUSLINE_RUNTIME_DIR/state/host-color"
echo 33 > "$STATUSLINE_RUNTIME_DIR/state/host-color/TestBox"
now=$(date +%s)
Q="$AGENT_TRACKER_HOME/data/claude"

footer() { TH_OUT="$(bash "$PROVIDER" "$@" 2>"$TH_TMP/err")"; TH_STATUS=$?; TH_ERR="$(cat "$TH_TMP/err")"; }
now_tsv() { printf 'ts\tdt\tcpu_pct\ttotal_gb\tused_gb\tavailable_gb\n%s\tx\t%s\t16.0\t%s\t5.0\n' "$1" "$2" "$3" \
    > "$RESOURCE_GUARD_DIR/state/now.tsv"; }

section "machine: name in its colour, memory and CPU from resource-guard"
now_tsv "$now" 42.7 14.6
footer machine
assert_status "exit 0" 0 "$TH_STATUS"
assert_eq "no stderr" "" "$TH_ERR"
assert_contains "name in its cached colour" "$TH_OUT" '#[fg=colour33,bold]TestBox#[default]'
assert_contains "memory 91 % used: red" "$TH_OUT" '#[fg=red]💾 14.6G/16.0G'
assert_contains "CPU 42 %: green" "$TH_OUT" '#[fg=green]⚙️  CPU 42%'
now_tsv $((now - 120)) 42.7 13.6
footer machine
assert_contains "resource-guard stopped: gray, with the age" "$TH_OUT" '#[fg=colour247]💾 13.6G/16.0G  ⚙️  CPU 42% (2m old)'
rm "$RESOURCE_GUARD_DIR/state/now.tsv"
footer machine
assert_eq "no resource-guard: the name only" '#[fg=colour33,bold]TestBox#[default]' "$TH_OUT"
assert_eq "  ...and no stderr" "" "$TH_ERR"

section "machine: each disk's available/total from resource-guard's disks.tsv"
disks_tsv() { { printf 'ts\tdt\tname\tmount\ttotal_gb\tavail_gb\n'; while [ $# -ge 3 ]; do
    printf '%s\tx\t%s\t/m\t%s\t%s\n' "$disk_ts" "$1" "$2" "$3"; shift 3; done; } > "$RESOURCE_GUARD_DIR/state/disks.tsv"; }
now_tsv "$now" 42.7 4.0
disk_ts=$now disks_tsv private 900.67 8.66 public 900.67 435.16 home 442.24 150.0 big 2048 1500
footer machine
assert_status "exit 0" 0 "$TH_STATUS"
assert_eq "no stderr" "" "$TH_ERR"
assert_contains "after the CPU, 99 % used: red, 1 decimal under 10G" "$TH_OUT" 'CPU 42%#[default]  💽 #[fg=red]private 8.7G/901G#[default]'
assert_contains "52 % used: green, whole G" "$TH_OUT" '#[fg=green]public 435G/901G#[default]'
assert_contains "66 % used: green" "$TH_OUT" '#[fg=green]home 150G/442G#[default]'
assert_contains "27 % used, over 1000G: in T" "$TH_OUT" '#[fg=green]big 1.5T/2.0T#[default]'
assert_contains "disks separated by a gray dot" "$TH_OUT" '#[default] #[fg=colour247]·#[default] #[fg=green]public'
disk_ts=$now disks_tsv sys 460.43 80.0
footer machine
assert_contains "one disk: no name; 82 % used: amber" "$TH_OUT" '💽 #[fg=yellow]80G/460G#[default]'
disk_ts=$((now - 600)) disks_tsv private 900.67 8.66 public 900.67 435.16
footer machine
assert_contains "disks.tsv 10 min old: gray" "$TH_OUT" '💽 #[fg=colour247]private 8.7G/901G#[default]'
rm "$RESOURCE_GUARD_DIR/state/disks.tsv"
footer machine
assert_not_contains "no disks.tsv: no disk part" "$TH_OUT" '💽'

section "quota-row N: the Nth account, its meters, resets and billing"
printf '{"ts":%s,"five_hour":{"used_percentage":75.6,"resets_at":%s},"seven_day":{"used_percentage":8,"resets_at":%s}}' \
    "$now" $((now + 7200)) $((now + 3 * 86400)) > "$Q/quota_latest.a.json"
printf '{"ts":%s,"five_hour":{"used_percentage":95,"resets_at":%s},"seven_day":{"used_percentage":40,"resets_at":%s}}' \
    "$now" $((now - 60)) $((now + 5 * 86400)) > "$Q/quota_latest.b.json"
printf '{"accounts":{"a":{"billing":{"price":"CHF 85.00","next_ts":%s}},"b":{"billing":null}}}' $((now + 21 * 86400 + 3600)) \
    > "$Q/quota_rules.json"
footer quota-row 1
assert_status "exit 0" 0 "$TH_STATUS"
assert_eq "no stderr" "" "$TH_ERR"
assert_contains "account name in capitals" "$TH_OUT" '#[fg=brightwhite,bold]A#[default]'
assert_contains "5h 75 %: yellow, padded to 3" "$TH_OUT" '#[fg=yellow] 75%'
assert_contains "7d 8 %: green, padded to 3" "$TH_OUT" '#[fg=green]  8%'
assert_contains "5h reset in 2 h" "$TH_OUT" '2h#[default]'
assert_contains "billing in days, with its price" "$TH_OUT" '21d#[default] #[fg=colour247](85 CHF)'
row1="$(printf '%s' "$TH_OUT" | sed 's/#\[[^]]*\]//g')"
footer quota-row 2
assert_contains "a 5h window already reset: 0 %, not 95 %" "$TH_OUT" '#[fg=green]  0%'
assert_contains "  ...and its reset shows now" "$TH_OUT" '#[fg=green]now'
assert_not_contains "no billing: no price" "$TH_OUT" 'CHF'
row2="$(printf '%s' "$TH_OUT" | sed 's/#\[[^]]*\]//g')"
assert_eq "one account billed, the other not: still the same width (padded blank, not omitted)" "${#row1}" "${#row2}"
footer quota-row 3
assert_eq "no 3rd account: an empty line" "" "$TH_OUT"
footer bogus
assert_status "unknown part: exit 2" 2 "$TH_STATUS"

section "quota-row N: the rows line up (the user, 2026-12-04: right-aligned, a shorter countdown shifted the whole row)"
printf '{"ts":%s,"five_hour":{"used_percentage":1,"resets_at":%s},"seven_day":{"used_percentage":9,"resets_at":%s}}' \
    "$now" $((now + 5 * 3600)) $((now + 3 * 86400 + 10 * 3600)) > "$Q/quota_latest.a.json"
printf '{"ts":%s,"seven_day":{"used_percentage":5,"resets_at":%s}}' "$now" $((now + 6 * 86400)) > "$Q/quota_latest.b.json"
printf '{"accounts":{"a":{"billing":{"price":"CHF 85.00","next_ts":%s}},"b":{"billing":{"price":"CHF 85.00","next_ts":%s}}}}' \
    $((now + 3 * 86400)) $((now + 16 * 86400)) > "$Q/quota_rules.json"
footer quota-row 1; row1="$(printf '%s' "$TH_OUT" | sed 's/#\[[^]]*\]//g')"
footer quota-row 2; row2="$(printf '%s' "$TH_OUT" | sed 's/#\[[^]]*\]//g')"
assert_eq "5h, 3d, 3d and --, 6d, 16d: the same width" "${#row1}" "${#row2}"
assert_contains "  ...each countdown padded on the left to 3" "$row2" 'Resets:  --,  6d, 16d (85 CHF)'

section "quota-row N: every countdown in 3 characters, days down to 48 h, then hours, then minutes (the user, 2026-12-06)"
printf '{"ts":%s,"five_hour":{"used_percentage":1,"resets_at":%s},"seven_day":{"used_percentage":9,"resets_at":%s}}' \
    "$now" $((now + 20 * 60)) $((now + 30 * 3600)) > "$Q/quota_latest.a.json"
printf '{"accounts":{"a":{"billing":{"price":"CHF 85.00","next_ts":%s}}}}' $((now + 10 * 3600)) > "$Q/quota_rules.json"
footer quota-row 1
assert_contains "5h in 20 min, 7d in 30 h, billing in 10 h" "$(printf '%s' "$TH_OUT" | sed 's/#\[[^]]*\]//g')" 'Resets: 20m, 30h, 10h (85 CHF)'

section "quota-row N: a stale reading (no active plan, most likely) grays the whole row, resets show -- not a stuck now (the user, 2026-12-07)"
printf '{"ts":%s,"five_hour":{"used_percentage":0,"resets_at":%s},"seven_day":{"used_percentage":0,"resets_at":%s}}' \
    $((now - 10000)) $((now - 9000)) $((now - 8000)) > "$Q/quota_latest.a.json"
printf '{"ts":%s,"five_hour":{"used_percentage":10,"resets_at":%s},"seven_day":{"used_percentage":14,"resets_at":%s}}' \
    "$now" $((now + 4 * 3600)) $((now + 32 * 3600)) > "$Q/quota_latest.b.json"
printf '{"accounts":{"a":{},"b":{"billing":{"price":"CHF 85.00","next_ts":%s}}}}' $((now + 12 * 86400)) > "$Q/quota_rules.json"
footer quota-row 1
assert_not_contains "stale: no severity colour (not even green for its 0%)" "$TH_OUT" '#[fg=green]'
assert_not_contains "  ...no yellow or red either" "$TH_OUT" '#[fg=yellow]'
assert_contains "  ...the account letter itself is gray, not bold white" "$TH_OUT" '#[fg=colour247]A#[default]'
assert_not_contains "  ...never \"now\"" "$TH_OUT" 'now'
row1="$(printf '%s' "$TH_OUT" | sed 's/#\[[^]]*\]//g')"
assert_contains "  ...every reset is --, not a leftover \"now\"" "$row1" 'Resets:  --,  --,  --'
footer quota-row 2
assert_contains "b (fresh) keeps its severity colour" "$TH_OUT" '#[fg=green]'
row2="$(printf '%s' "$TH_OUT" | sed 's/#\[[^]]*\]//g')"
assert_eq "a stale row still lines up with b's" "${#row1}" "${#row2}"

harness_summary
