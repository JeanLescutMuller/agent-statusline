#!/bin/bash
# Tests for providers/iterm2_statusbar.py: the footer's tmux styles turned into iTerm2's HTML, each tile end to end on
# hand-written inputs (the same as test_provider_tmux.sh's), the failures a tile shows, and the registration with
# iTerm2 against a fake iterm2 module (tests/fixtures/fake_iterm2/: no iTerm2, no Mac needed).
set -uo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/harness.sh"

SCRIPT="$REPO_ROOT/providers/iterm2_statusbar.py"
PY="$(command -v python3)"
th_tmp_runtime
export HOME="$TH_TMP/home" JR_MACHINE_NAME=TestBox RESOURCE_GUARD_DIR="$TH_TMP/rg" AGENT_TRACKER_HOME="$TH_TMP/tracker"
export AGENT_STATUSLINE_FOOTER="$REPO_ROOT/providers/tmux-footer-command.sh"
mkdir -p "$HOME" "$RESOURCE_GUARD_DIR/state" "$AGENT_TRACKER_HOME/data/claude" "$STATUSLINE_RUNTIME_DIR/state/host-color"
echo 33 > "$STATUSLINE_RUNTIME_DIR/state/host-color/TestBox"
now=$(date +%s)
Q="$AGENT_TRACKER_HOME/data/claude"

# conv <tmux text> [plain]: tmux_to_html of it
conv() {
    TH_OUT="$("$PY" -I -B -c 'import sys; sys.path.insert(0, sys.argv[1]); import iterm2_statusbar as m
print(m.tmux_to_html(sys.argv[2], sys.argv[3] != "plain"))' "$REPO_ROOT/providers" "$1" "${2:-}")"
}
tile() { th_run "$PY" -I -B "$SCRIPT" --render "$@"; }

section "tmux styles -> iTerm2 HTML"
conv '#[fg=green]⚙️  CPU 42%#[default]'
assert_eq "fg=green -> <font color>, default closes it" '<font color="#5fd75f">⚙️  CPU 42%</font>' "$TH_OUT"
conv '#[fg=colour33,bold]TestBox#[default]  rest'
assert_eq "colour33 -> xterm #0087ff, bold -> <b>, then unstyled" '<font color="#0087ff"><b>TestBox</b></font>  rest' "$TH_OUT"
conv '#[fg=colour247]a#[fg=red]b#[default]c'
assert_eq "colour247 (gray ramp) and a change of colour without default" \
    '<font color="#9e9e9e">a</font><font color="#ff5f5f">b</font>c' "$TH_OUT"
conv '#[fg=#123abc]x#[fg=nosuch]y'
assert_eq "#rrggbb kept, an unknown name uncoloured" '<font color="#123abc">x</font>y' "$TH_OUT"
conv '#[fg=yellow]a #[default]'
assert_eq "spaces get no tag, trailing spaces trimmed" '<font color="#ffd75f">a </font>' "$TH_OUT"
conv '#[align=left,bg=colour236,fill=default]A & <b> # x'
assert_eq "& < > escaped, bg/align/fill ignored, a lone # kept" 'A &amp; &lt;b&gt; # x' "$TH_OUT"
conv '#[fg=green,bold]A#[default] #[fg=red]x' plain
assert_eq "Colours off: no <font>, <b> kept" '<b>A</b> x' "$TH_OUT"

section "tile machine: the footer's machine part, coloured"
printf 'ts\tdt\tcpu_pct\ttotal_gb\tused_gb\tavailable_gb\n%s\tx\t42.7\t16.0\t4.0\t12.0\n' "$now" > "$RESOURCE_GUARD_DIR/state/now.tsv"
printf 'ts\tdt\tname\tmount\ttotal_gb\tavail_gb\n%s\tx\tsys\t/\t460.43\t80.0\n' "$now" > "$RESOURCE_GUARD_DIR/state/disks.tsv"
tile machine
assert_status "exit 0" 0 "$TH_STATUS"
assert_eq "no stderr" "" "$TH_ERR"
assert_contains "name in its colour, bold" "$TH_OUT" '<font color="#0087ff"><b>TestBox</b></font>'
assert_contains "memory 25 %: green" "$TH_OUT" '<font color="#5fd75f">💾 4.0G/16.0G</font>'
assert_contains "CPU 42 %: green" "$TH_OUT" '<font color="#5fd75f">⚙️  CPU 42%</font>'
assert_contains "disk 82 % used: amber" "$TH_OUT" '<font color="#ffd75f">80G/460G</font>'
assert_not_contains "no tmux style left" "$TH_OUT" '#['
tile machine --plain
assert_not_contains "--plain: no <font>" "$TH_OUT" '<font'
assert_contains "--plain: the text itself" "$TH_OUT" '💾 4.0G/16.0G  ⚙️  CPU 42%'

section "tiles account-1, account-2: one Claude account each"
printf '{"ts":%s,"five_hour":{"used_percentage":75.6,"resets_at":%s},"seven_day":{"used_percentage":8,"resets_at":%s}}' \
    "$now" $((now + 7200)) $((now + 3 * 86400)) > "$Q/quota_latest.a.json"
printf '{"ts":%s,"five_hour":{"used_percentage":95,"resets_at":%s},"seven_day":{"used_percentage":40,"resets_at":%s}}' \
    $((now - 3600)) $((now + 7200)) $((now + 5 * 86400)) > "$Q/quota_latest.b.json"
printf '{"accounts":{"a":{"billing":{"price":"CHF 85.00","next_ts":%s}},"b":{"billing":null}}}' $((now + 21 * 86400 + 3600)) \
    > "$Q/quota_rules.json"
tile account-1
assert_status "exit 0" 0 "$TH_STATUS"
assert_contains "account A, bold white" "$TH_OUT" '<font color="#ffffff"><b>A</b></font>'
assert_contains "5h 75 %: amber" "$TH_OUT" '<font color="#ffd75f"> 75%</font>'
assert_contains "7d 8 %: green" "$TH_OUT" '<font color="#5fd75f">  8%</font>'
assert_contains "billing with its price" "$TH_OUT" '(85 CHF)'
tile account-2
assert_contains "account B's reading 1 h old: the whole row gray" "$TH_OUT" '<font color="#9e9e9e">B</font>'
assert_not_contains "  ...no severity colour" "$TH_OUT" '#ff5f5f'
rm "$Q/quota_latest.b.json"
tile account-2
assert_status "no second account: exit 0" 0 "$TH_STATUS"
assert_eq "  ...and an empty tile" "" "$TH_OUT"

section "failures show in the tile, never break it"
AGENT_STATUSLINE_FOOTER="$TH_TMP/missing.sh" tile machine
assert_contains "footer missing: a ⚠ with bash's reason" "$TH_OUT" '⚠ agent-statusline: '
printf '#!/bin/bash\nsleep 10\n' > "$TH_TMP/slow.sh"
start=$(date +%s)
AGENT_STATUSLINE_FOOTER="$TH_TMP/slow.sh" tile machine
assert_eq "footer hangs: a ⚠ after the timeout" '⚠ agent-statusline: the footer took over 4 s' "$TH_OUT"
assert_eq "  ...and it returns within 6 s" 1 "$(( $(date +%s) - start <= 6 ))"
printf '#!/bin/bash\necho "<x> & y" >&2; exit 3\n' > "$TH_TMP/bad.sh"
AGENT_STATUSLINE_FOOTER="$TH_TMP/bad.sh" tile machine
assert_eq "footer fails: its last stderr line, escaped" '⚠ agent-statusline: &lt;x&gt; &amp; y' "$TH_OUT"
printf '#!/bin/bash\necho "PATH=$PATH"\n' > "$TH_TMP/path.sh"
AGENT_STATUSLINE_FOOTER="$TH_TMP/path.sh" PATH=/usr/bin:/bin tile machine
assert_contains "launchd's bare PATH gets Homebrew's (jq)" "$TH_OUT" 'PATH=/opt/homebrew/bin:/usr/local/bin:'
th_run "$PY" -I -B "$SCRIPT" --render nosuch
assert_status "an unknown tile: exit 1" 1 "$TH_STATUS"
assert_contains "  ...with the usage" "$TH_ERR" 'machine|account-1|account-2'

section "registration with iTerm2 (fake iterm2 module)"
th_run "$PY" -I -B -c '
import asyncio, sys
sys.path[:0] = [sys.argv[1], sys.argv[2]]
import iterm2, iterm2_statusbar as m
asyncio.run(m.main("conn"))
for c in iterm2.REGISTERED:
    a = c.kwargs
    print(a["identifier"], a["update_cadence"], a["format"], c.connection, c.rpc.__name__,
          [(k.key, k.default) for k in a["knobs"]], a["short_description"], sep="|")
c = iterm2.REGISTERED[0]
print(asyncio.run(c.rpc(knobs={"colours": True})))
print(asyncio.run(c.rpc(knobs={"colours": False})))
' "$TESTS_DIR/fixtures/fake_iterm2" "$REPO_ROOT/providers"
assert_status "exit 0" 0 "$TH_STATUS"
assert_eq "no stderr" "" "$TH_ERR"
mapfile -t lines <<< "$TH_OUT"
assert_eq "tile 1: machine, every 5 s, HTML, its own function name, a Colours checkbox (on)" \
    "local.agent-statusline.machine|5|HTML|conn|agent_statusline_machine|[('colours', True)]|agent-statusline: machine" "${lines[0]}"
assert_eq "tile 2: account 1" \
    "local.agent-statusline.account-1|5|HTML|conn|agent_statusline_account_1|[('colours', True)]|agent-statusline: account 1" "${lines[1]}"
assert_eq "tile 3: account 2" \
    "local.agent-statusline.account-2|5|HTML|conn|agent_statusline_account_2|[('colours', True)]|agent-statusline: account 2" "${lines[2]}"
assert_contains "iTerm2 calling tile 1, Colours on: coloured" "${lines[3]}" '<font color="#5fd75f">💾 4.0G/16.0G</font>'
assert_not_contains "  ...Colours off: no <font>" "${lines[4]}" '<font'
assert_contains "  ...but the same text" "${lines[4]}" '💾 4.0G/16.0G'

harness_summary
