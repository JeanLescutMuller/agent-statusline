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
assert_contains "name in its cached colour" "$TH_OUT" '#[fg=colour33,bold]TestBox #[default]'
assert_contains "memory 91 % used: red" "$TH_OUT" '#[fg=red]💾 14.6/16.0'
assert_contains "CPU 42 %: green, no \"CPU\"" "$TH_OUT" '#[fg=green]🧠 42%'
now_tsv $((now - 120)) 42.7 13.6
footer machine
assert_contains "resource-guard stopped: gray, with the age" "$TH_OUT" '#[fg=colour247]🧠 42%  💾 13.6/16.0 (2m old)'
rm "$RESOURCE_GUARD_DIR/state/now.tsv"
footer machine
assert_eq "no resource-guard: the name only" '#[fg=colour33,bold]TestBox #[default]' "$TH_OUT"
assert_eq "  ...and no stderr" "" "$TH_ERR"

section "machine: each disk's available/total from resource-guard's disks.tsv"
disks_tsv() { { printf 'ts\tdt\tname\tmount\ttotal_gb\tavail_gb\n'; while [ $# -ge 3 ]; do
    printf '%s\tx\t%s\t/m\t%s\t%s\n' "$disk_ts" "$1" "$2" "$3"; shift 3; done; } > "$RESOURCE_GUARD_DIR/state/disks.tsv"; }
now_tsv "$now" 42.7 4.0
disk_ts=$now disks_tsv private 900.67 8.66 public 900.67 435.16 home 442.24 150.0 big 2048 1500 sys 107.0 101.5
footer machine
assert_status "exit 0" 0 "$TH_STATUS"
assert_eq "no stderr" "" "$TH_ERR"
assert_contains "after the memory, used/total, 99 % used: red, private shown as priv" "$TH_OUT" '4.0/16.0#[default]  💽 #[fg=red]priv 892/901#[default]'
assert_contains "used under 10: 1 decimal" "$TH_OUT" '#[fg=green]sys 5.5/107#[default]'
assert_not_contains "no unit anywhere" "$(printf '%s' "$TH_OUT" | sed 's/#\[[^]]*\]//g')" 'G'
assert_contains "52 % used: green, public shown as pub" "$TH_OUT" '#[fg=green]pub 466/901#[default]'
assert_contains "66 % used: green" "$TH_OUT" '#[fg=green]home 292/442#[default]'
assert_contains "27 % used, over 1000 GB: still GB, no T" "$TH_OUT" '#[fg=green]big 548/2048#[default]'
assert_contains "disks separated by a gray dot" "$TH_OUT" '#[default] #[fg=colour247]·#[default] #[fg=green]pub'
disk_ts=$now disks_tsv sys 460.43 80.0
footer machine
assert_contains "one disk: no name; 82 % used: amber" "$TH_OUT" '💽 #[fg=yellow]380/460#[default]'
disk_ts=$((now - 600)) disks_tsv private 900.67 8.66 public 900.67 435.16
footer machine
assert_contains "disks.tsv 10 min old: gray" "$TH_OUT" '💽 #[fg=colour247]priv 892/901#[default]'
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
printf '{"accounts":{"a":{"billing":{"price":"CHF 85.00","next_ts":%s}},"b":{"billing":{"price":"CHF 85.00","next_ts":%s}}}}' \
    $((now + 22 * 86400 + 3600)) $((now + 12 * 86400)) > "$Q/quota_rules.json"
footer quota-row 1
assert_contains "a stale row with a billing day still counts down to it (the user, 2026-12-21: from the stated day, not the reading)" \
    "$(printf '%s' "$TH_OUT" | sed 's/#\[[^]]*\]//g')" 'Resets:  --,  --, 22d (85 CHF)'

section "other-machine: the other machine's row, read over ssh (a fake ssh running the remote command under sh)"
# The fake ssh: logs its arguments, counts its calls, then does what $TH_TMP/ssh.mode says: up (runs the remote
# command with the other machine's HOME and name, under POSIX sh), down (ssh's 255), slow (hangs 10 s).
PEER_HOME="$TH_TMP/peer"
mkdir -p "$PEER_HOME/opt/resource-guard/state"
cat > "$TH_TMP/ssh" <<'SSH'
#!/bin/bash
printf '%s\n' "$*" >> "$TH_TMP/ssh.log"
echo call >> "$TH_TMP/ssh.count"
while [ "$1" = -o ]; do shift 2; done
host="$1" remote="$2"
case "$(cat "$TH_TMP/ssh.mode")" in
    down) exit 255 ;;
    slow) sleep 10 ;;
esac
exec env -u RESOURCE_GUARD_DIR HOME="$PEER_HOME" JR_MACHINE_NAME="$(cat "$TH_TMP/ssh.name")" sh -c "$remote"
SSH
chmod +x "$TH_TMP/ssh"
export TH_TMP PEER_HOME STATUSLINE_PEER_SSH="$TH_TMP/ssh" STATUSLINE_PEER_HOST=peer1
echo up > "$TH_TMP/ssh.mode"; echo PeerBox > "$TH_TMP/ssh.name"
echo 99 > "$STATUSLINE_RUNTIME_DIR/state/host-color/PeerBox"
peer_now() { printf 'ts\tdt\tcpu_pct\ttotal_gb\tused_gb\tavailable_gb\n%s\tx\t%s\t16.0\t%s\t2.0\n' "$1" "$2" "$3" \
    > "$PEER_HOME/opt/resource-guard/state/now.tsv"; }
calls() { if [ -f "$TH_TMP/ssh.count" ]; then wc -l < "$TH_TMP/ssh.count" | tr -d ' '; else echo 0; fi; }
expire() { echo $((now - 60)) > "$STATUSLINE_RUNTIME_DIR/state/peer/$1.timestamp"; }   # its 5-s cache, run out
peer_now "$now" 95.2 6.0
printf 'ts\tdt\tname\tmount\ttotal_gb\tavail_gb\n%s\tx\tsys\t/\t460.43\t30.0\n' "$now" > "$PEER_HOME/opt/resource-guard/state/disks.tsv"
footer other-machine
assert_status "exit 0" 0 "$TH_STATUS"
assert_eq "no stderr" "" "$TH_ERR"
assert_contains "the other machine's own name, in its colour" "$TH_OUT" '#[fg=colour99,bold]PeerBox #[default]'
assert_contains "its memory, 37 % used: green" "$TH_OUT" '#[fg=green]💾  6.0/16.0'
assert_contains "its CPU 95 %: red" "$TH_OUT" '#[fg=red]🧠 95%'
assert_contains "its disk, 93 % used: red" "$TH_OUT" '💽 #[fg=red]430/460'
assert_not_contains "not this machine's readings" "$TH_OUT" 'TestBox'
log="$(cat "$TH_TMP/ssh.log")"
assert_contains "ssh never asks for a password" "$log" '-o BatchMode=yes -o ConnectTimeout=3'
assert_contains "one kept connection, its socket named after the host" "$log" \
    "-o ControlMaster=auto -o ControlPath=$STATUSLINE_RUNTIME_DIR/state/ssh/%n -o ControlPersist=120 peer1 "
assert_eq "the sockets' folder is private" 700 "$(stat -c %a "$STATUSLINE_RUNTIME_DIR/state/ssh" 2>/dev/null || stat -f %Lp "$STATUSLINE_RUNTIME_DIR/state/ssh")"
footer other-machine
assert_eq "again within 5 s: from the cache, no ssh" 1 "$(calls)"
expire peer1; peer_now "$now" 10 6.0
footer other-machine
assert_eq "5 s later: ssh again" 2 "$(calls)"
assert_contains "  ...the new reading" "$TH_OUT" '#[fg=green]🧠 10%'

section "other-machine: unreachable (the Mac asleep or away), slow, or without resource-guard"
echo down > "$TH_TMP/ssh.mode"; expire peer1
footer other-machine
assert_contains "unreachable: the last reading stays" "$TH_OUT" '#[fg=colour99,bold]PeerBox #[default]'
echo up > "$TH_TMP/ssh.mode"; expire peer1; peer_now $((now - 600)) 10 6.0
footer other-machine
assert_contains "a reading 10 min old: gray, with its age" "$TH_OUT" '#[fg=colour247]🧠 10%  💾  6.0/16.0 (10m old)'
echo down > "$TH_TMP/ssh.mode"
STATUSLINE_PEER_HOST=peer2 footer other-machine
assert_eq "never reached: its host, gray, unreachable" '#[fg=colour247]peer2 unreachable#[default]' "$TH_OUT"
echo slow > "$TH_TMP/ssh.mode"
start=$(date +%s)
STATUSLINE_PEER_HOST=peer3 footer other-machine
assert_eq "ssh hanging: given up after 4 s" 1 "$(( $(date +%s) - start <= 6 ))"
assert_contains "  ...and unreachable" "$TH_OUT" 'peer3 unreachable'
echo up > "$TH_TMP/ssh.mode"; rm "$PEER_HOME/opt/resource-guard/state/now.tsv" "$PEER_HOME/opt/resource-guard/state/disks.tsv"
STATUSLINE_PEER_HOST=peer4 footer other-machine
assert_eq "reached, no resource-guard there: its name only" '#[fg=colour99,bold]PeerBox #[default]' "$TH_OUT"
echo 'bad name;rm' > "$TH_TMP/ssh.name"
STATUSLINE_PEER_HOST=peer5 footer other-machine
assert_contains "a name that is not one: the ssh host instead" "$TH_OUT" 'peer5   #[default]'
echo PeerBox > "$TH_TMP/ssh.name"

section "short names (the user, 2026-12-08): the Mac shown as MacBook, its colour still its own name's"
echo chan-lescut-macbook-pro > "$TH_TMP/ssh.name"; echo 141 > "$STATUSLINE_RUNTIME_DIR/state/host-color/chan-lescut-macbook-pro"
STATUSLINE_PEER_HOST=peer6 footer other-machine
assert_contains "chan-lescut-macbook-pro shown as MacBook, in its own colour" "$TH_OUT" '#[fg=colour141,bold]MacBook #[default]'
echo PeerBox > "$TH_TMP/ssh.name"

section "the two machine rows line up: name, memory and CPU at fixed widths (the user, 2026-12-08)"
now_tsv "$now" 5.4 4.2; footer machine; row1="$(printf '%s' "$TH_OUT" | sed 's/#\[[^]]*\]//g')"
peer_now "$now" 100 13.8; echo up > "$TH_TMP/ssh.mode"; echo chan-lescut-macbook-pro > "$TH_TMP/ssh.name"
STATUSLINE_PEER_HOST=peer7 footer other-machine; row2="$(printf '%s' "$TH_OUT" | sed 's/#\[[^]]*\]//g')"
echo PeerBox > "$TH_TMP/ssh.name"
assert_eq "this machine (TestBox, 5 %, 4.2 GB) and the other (MacBook, 100 %, 13.8 GB): the same up to the disks, CPU first" \
    "TestBox   🧠  5%  💾  4.2/16.0|MacBook   🧠100%  💾 13.8/16.0" "${row1%%  💽*}|${row2%%  💽*}"
r1="${row1%%💽*}"; r2="${row2%%💽*}"
assert_eq "  ...the disks start at the same column" "${#r1}" "${#r2}"

section "other-machine: which machine, by this machine's name"
: > "$TH_TMP/ssh.log"
JR_MACHINE_NAME=BabisNAS STATUSLINE_PEER_HOST='' footer other-machine
assert_contains "on BabisNAS: the Mac (ssh host macbook)" "$(cat "$TH_TMP/ssh.log")" ' macbook '
JR_MACHINE_NAME=chan-lescut-macbook-pro STATUSLINE_PEER_HOST='' footer other-machine
assert_contains "on the Mac: the NAS (ssh host babisnas)" "$(cat "$TH_TMP/ssh.log")" ' babisnas '
: > "$TH_TMP/ssh.log"; rm -f "$TH_TMP/ssh.count"
STATUSLINE_PEER_HOST='' footer other-machine
assert_eq "another machine: an empty row" "" "$TH_OUT"
assert_eq "  ...and no ssh" 0 "$(calls)"
STATUSLINE_PEER_HOST='a b;c' footer other-machine
assert_eq "a host that is not one: an empty row, no ssh" "0|" "$(calls)|$TH_OUT"

harness_summary
