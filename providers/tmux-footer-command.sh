#!/bin/bash
# tmux footer: the parts tmux shows in its 2-line status bar (my-setup's tmux.conf runs this every status-interval).
#   tmux-footer-command.sh machine      -> the machine's short name in its statusline colour, 🧠 CPU %, 💾 memory
#                                          used/total in GB, 💽 each disk's used/total in GB ("priv 892/901 · pub
#                                          466/901"; one disk: no name); no unit, no "CPU" (the user, 2026-12-08)
#   tmux-footer-command.sh other-machine -> the same for the other machine (the Mac on the NAS, the NAS on the Mac),
#                                          read over ssh (src/statusline/refresh-peer.sh), cached PEER_TTL_S
#   tmux-footer-command.sh quota-row N  -> the Nth Claude account (by name): "A  5h [bar] x%  7d [bar] y%  Resets: 5h, 7d, billing (price)"
#                                          every field at a fixed width, so the rows line up; a reading older than
#                                          QUOTA_STALE_S (no active plan, most likely) grays the whole row and its
#                                          resets read "--" instead of a stuck "now"
# Prints tmux styles (#[fg=...]), not ANSI: format.sh's colour variables are replaced by tmux ones, so the thresholds,
# bars and countdowns are the Claude status line's own.
# Reads: resource-guard's state/now.tsv (memory and CPU, every 5 s) and state/disks.tsv (every 60 s; RESOURCE_GUARD_DIR), agent-tracker's
# data/claude/quota_latest.<name>.json and quota_rules.json (AGENT_TRACKER_HOME), this repo's state/host-color/.
# The other machine's same two files, over ssh (refresh-peer.sh).
# Writes nothing but its caches: the host colours, the other machine's last reading (state/peer/<host>), the ssh
# connection's socket (state/ssh/).
set -uo pipefail
# printf reads and writes numbers in the locale: on the Mac (fr_CH, decimal ","), %.1f of now.tsv's "14.02" fails as an
# invalid number and prints 0,0 (the user, 2026-12-08: "0,0G/0,0G" on the MacBook). now.tsv always uses ".".
export LC_NUMERIC=C

lib_dir="${STATUSLINE_LIB_DIR:-$HOME/opt/agent-statusline/src/statusline}"
source "$lib_dir/cache.sh"
source "$lib_dir/format.sh"
statusline_cache_init

# format.sh's colours as tmux styles. The grays are lighter than the terminal's: the footer's background is dark slate.
STATUSLINE_RESET='#[default]'
STATUSLINE_GRAY_1='#[fg=brightwhite]'
STATUSLINE_GRAY_4='#[fg=colour247]'
STATUSLINE_GREEN='#[fg=green]'
STATUSLINE_YELLOW='#[fg=yellow]'
STATUSLINE_RED='#[fg=red]'
STATUSLINE_BAR_EMPTY='#[fg=colour244]'

now="$(date '+%s')"
STALE_S=30    # resource-guard writes now.tsv every 5 s: older than 30 s = its service is not running
DISK_STALE_S=180   # ... and disks.tsv every 60 s: older than 3 min = the same
DISK_YELLOW=80     # disk % used: amber from 80, red from 90 (format.sh's red) (the user, 2026-12-08)
PEER_TTL_S=5        # the other machine's readings, fetched at most this often: its resource-guard writes every 5 s
PEER_TIMEOUT_S=4    # ... and never waited on longer (ssh ConnectTimeout is 3 s)
# this machine's name:the other machine's ssh host (skill machine-name's names; my-setup's ssh_config's hosts)
PEERS="BabisNAS:macbook chan-lescut-macbook-pro:babisnas"
QUOTA_STALE_S=900   # the quota poller refreshes a reading every <=480 s while it can (claude-quota.sh); older than this
                    # means it has stopped succeeding for that account (no active plan, most likely) - same threshold as
                    # my-setup's selector (claude_account_menu.py's FRESH_S), for the same reason

# meter <label> <pct> <reset_ts> [gray]: "5h [bar]  x%", the % padded to 3 so the account rows line up; a window whose
# reset has passed shows 0% (agent-tracker's FOR_READERS.md rule 8); no reading: a dash. gray=1: severity colour
# replaced by gray (the account's own reading is stale: a 0% or a bar would otherwise read as "all clear", not "unknown").
meter() {
    local label="$1" pct="$2" reset="$3" gray="${4:-0}" color bar
    if [ -z "$pct" ]; then
        statusline_bar 0 8 "" bar
        printf '%s%s%s [%s] %s   –%s' "$STATUSLINE_GRAY_4" "$label" "$STATUSLINE_RESET" "$bar" "$STATUSLINE_GRAY_4" "$STATUSLINE_RESET"
        return
    fi
    [[ "$reset" =~ ^[0-9]+$ ]] && [ "$reset" -le "$now" ] && pct=0
    if [ "$gray" = 1 ]; then color="$STATUSLINE_GRAY_4"; else statusline_severity_color "$pct" 70 color; fi
    statusline_bar "$pct" 8 "$color" bar
    printf '%s%s%s [%s] %s%3s%%%s' "$color" "$label" "$STATUSLINE_RESET" "$bar" "$color" "$pct" "$STATUSLINE_RESET"
}

# gb <GB>: no unit (the user, 2026-12-08: every number here is in GB): 8.7, 435, 2048
gb() { awk -v g="$1" 'BEGIN { if (g < 9.95) printf "%.1f", g; else printf "%.0f", g }'; }

# short <name>: the name shown for a machine or a disk, shorter than its own (the user, 2026-12-08); else the name
SHORT="chan-lescut-macbook-pro:MacBook private:priv public:pub"
NAME_W=8   # the longest name shown, BabisNAS: a longer one is not cut, it only shifts its own row
short() {
    local pair
    for pair in $SHORT; do [ "${pair%%:*}" = "$1" ] && { printf '%s' "${pair#*:}"; return; }; done
    printf '%s' "$1"
}

# disks <disks.tsv text>: "  💽 priv 892/901 · pub 466/901", each disk's used/total (the user, 2026-12-08: used, not
# available) coloured by its % used; one disk: no name; a reading older than DISK_STALE_S: all gray; missing or empty:
# nothing
disks() {
    local text="$1" ts name total avail n pct color out="" sep=""
    [ -n "$text" ] || return
    n=$(($(printf '%s\n' "$text" | wc -l) - 1))
    while IFS=$'\t' read -r ts _ name _ total avail; do
        [[ "$ts" =~ ^[0-9]+$ ]] && [[ "$total" =~ ^[0-9.]+$ ]] && [[ "$avail" =~ ^[0-9.]+$ ]] || continue
        if [ $((now - ts)) -gt "$DISK_STALE_S" ]; then
            color="$STATUSLINE_GRAY_4"
        else
            pct=$(awk -v a="$avail" -v t="$total" 'BEGIN { printf "%d", (t > 0 ? 100 - a * 100 / t : 0) }')
            statusline_severity_color "$pct" "$DISK_YELLOW" color
        fi
        [ "$n" -gt 1 ] || name=""
        [ -z "$name" ] || name="$(short "$name") "
        out="${out}${sep}${color}${name}$(gb "$(awk -v a="$avail" -v t="$total" 'BEGIN { print t - a }')")/$(gb "$total")${STATUSLINE_RESET}"
        sep=" ${STATUSLINE_GRAY_4}·${STATUSLINE_RESET} "
    done < <(printf '%s\n' "$text" | tail -n +2)
    [ -n "$out" ] && printf '  💽 %s' "$out"
}

# machine_row <name> <colour> <now.tsv text> <disks.tsv text>: the name in its colour, then CPU, memory and disks, the
# name, CPU and memory each at a fixed width, so this machine's row and the other machine's line up (the user,
# 2026-12-08): the name padded to NAME_W, CPU " 14%" (3, then %), memory " 9.6/31.1" (4+1+4: under 100 GB). The CPU's
# icon 🧠 (the user, 2026-12-08): always 2 columns wide, where ⚙️ was 1 or 2 depending on the terminal.
machine_row() {
    local name="$1" color="$2" now_text="$3" disks_text="$4" age ts="" cpu="" total="" used="" mem_pct
    printf '#[fg=colour%s,bold]%-*s#[default]' "$color" "$NAME_W" "$(short "$name")"
    { IFS=$'\t' read -r _; IFS=$'\t' read -r ts _ cpu total used _; } 2>/dev/null <<< "$now_text"
    [[ "$ts" =~ ^[0-9]+$ ]] && [[ "$total" =~ ^[0-9.]+$ ]] && [[ "$used" =~ ^[0-9.]+$ ]] || { printf '\n'; return; }
    if [ $((now - ts)) -gt "$STALE_S" ]; then   # stale: gray, no severity colour, and how old
        statusline_format_remaining $((now - ts)) age
        printf '  %s🧠%3s%%  💾 %4.1f/%4.1f (%s old)%s' "$STATUSLINE_GRAY_4" "${cpu%.*}" "$used" "$total" \
            "$age" "$STATUSLINE_RESET"
        disks "$disks_text"
        printf '\n'
        return
    fi
    # CPU first, then memory (the user, 2026-12-08)
    if [[ "$cpu" =~ ^[0-9.]+$ ]]; then
        statusline_severity_color "${cpu%.*}" 70 color
        printf '  %s🧠%3s%%%s' "$color" "${cpu%.*}" "$STATUSLINE_RESET"
    fi
    mem_pct=$(awk -v u="$used" -v t="$total" 'BEGIN { printf "%d", (t > 0 ? u * 100 / t : 0) }')
    statusline_severity_color "$mem_pct" 70 color
    printf '  %s💾 %4.1f/%4.1f%s' "$color" "$used" "$total" "$STATUSLINE_RESET"
    disks "$disks_text"
    printf '\n'
}

machine() {
    local d="${RESOURCE_GUARD_DIR:-$HOME/opt/resource-guard}/state"
    statusline_read_host
    machine_row "$STATUSLINE_HOSTNAME" "$STATUSLINE_HOST_COLOR" "$(cat "$d/now.tsv" 2>/dev/null)" \
        "$(cat "$d/disks.tsv" 2>/dev/null)"
}

# other_machine: the same row for the other machine (the user, 2026-12-08: the Mac's resources while working on the
# NAS, and the NAS's on the Mac), its readings fetched over ssh by refresh-peer.sh: at most every PEER_TTL_S, under the
# cache's lock (one fetch for every tmux client), never longer than PEER_TIMEOUT_S. Unreachable (the Mac asleep or
# away): the last reading stays, gray with its age once older than STALE_S; never reached: "<host> unreachable".
# The other machine: STATUSLINE_PEER_HOST (an ssh host), else by this machine's name (PEERS); none: an empty row.
other_machine() {
    local host="${STATUSLINE_PEER_HOST:-}" cache text name rest now_text disks_text pair
    if [ -z "$host" ]; then
        statusline_read_host
        for pair in $PEERS; do [ "${pair%%:*}" = "$STATUSLINE_HOSTNAME" ] && host="${pair#*:}"; done
    fi
    [[ "$host" =~ ^[A-Za-z0-9._-]+$ ]] || { printf '\n'; return; }
    cache="$STATUSLINE_STATE_DIR/peer/$host"
    statusline_refresh_if_stale "$cache" "$PEER_TTL_S" "peer-$host" $((PEER_TIMEOUT_S * 3)) "$PEER_TIMEOUT_S" "$now" \
        bash "$lib_dir/refresh-peer.sh" "$host" "$STATUSLINE_STATE_DIR/ssh"
    if [ ! -s "$cache" ]; then
        printf '%s%s unreachable%s\n' "$STATUSLINE_GRAY_4" "$host" "$STATUSLINE_RESET"
        return
    fi
    text="$(cat "$cache")"
    name="${text%%$'\n'*}"
    rest="${text#*$'\n'}"
    now_text="${rest%%$'\034'*}"
    disks_text="${rest#*$'\034'}"
    disks_text="${disks_text#$'\n'}"
    [[ "$name" =~ ^[A-Za-z0-9-]+$ ]] || name="$host"
    statusline_host_color "$name"
    machine_row "$name" "$STATUSLINE_HOST_COLOR" "$now_text" "$disks_text"
}

# pad <width> <styled text>: spaces before the text up to <width> visible characters (tmux #[...] styles not counted), so
# the countdowns keep one width (3: statusline_format_remaining) and the right-aligned rows line up (the user, 2026-12-04:
# "5h" vs "--", "3d" vs "16d").
pad() {
    local width="$1" text="$2" visible
    visible="$(printf '%s' "$text" | sed 's/#\[[^]]*\]//g')"
    printf '%*s%s' $((width - ${#visible} > 0 ? width - ${#visible} : 0)) '' "$text"
}

quota_row() {
    local n="$1" quota_dir name="" f p5="" r5="" p7="" r7="" ts="" stale=0 bill_ts="" price="" five_part week_part bill_part
    quota_dir="${AGENT_TRACKER_HOME:-$HOME/opt/agent-tracker}/data/claude"
    # the Nth account by name (a, b, ...): one row each
    for f in "$quota_dir"/quota_latest.*.json; do
        [ -r "$f" ] || continue
        n=$((n - 1))
        [ "$n" -eq 0 ] && { name="${f##*/quota_latest.}"; name="${name%.json}"; break; }
    done
    [ -n "$name" ] || { printf '\n'; return; }
    read -r p5 r5 p7 r7 ts < <(jq -r '[.five_hour.used_percentage, .five_hour.resets_at, .seven_day.used_percentage,
        .seven_day.resets_at, .ts] | map(if . == null then "-" else (if type == "number" then floor else . end | tostring) end)
        | join(" ")' "$f" 2>/dev/null)
    [ "$p5" = - ] && p5=""; [ "$p7" = - ] && p7=""
    # stale: the reading itself is old (see QUOTA_STALE_S above) - gray the whole row instead of a severity colour,
    # and its resets show -- instead of a leftover "now" (the user, 2026-12-07: account a cancelled, its window's
    # resets_at stayed in the past forever since nothing refreshes it any more)
    [[ "$ts" =~ ^[0-9]+$ ]] && [ $((now - ts)) -le "$QUOTA_STALE_S" ] || stale=1
    # billing: quota_rules.json's stated day and price ("CHF 85.00" shown as "85 CHF"); null on a machine without it,
    # or on an account with no current subscription (billing.json has no day_of_month for it)
    read -r bill_ts price < <(jq -r --arg a "$name" '.accounts[$a].billing // {} | "\(.next_ts // "-") \(.price // ""
        | sub("^(?<c>[A-Z]+) (?<n>[0-9]+)(\\.00)?$"; "\(.n) \(.c)"))"' "$quota_dir/quota_rules.json" 2>/dev/null)
    # price width: the widest "(<price>)" over every account in quota_rules.json, so a row without one (no current
    # subscription) still ends at the same column as a row with one (the user, 2026-12-07: account a cancelled,
    # right-aligned so its shorter row shifted right of b's)
    price_width=$(jq -r '[.accounts[].billing.price // empty
        | sub("^(?<c>[A-Z]+) (?<n>[0-9]+)(\\.00)?$"; "(\(.n) \(.c))") | length] | max // 0' \
        "$quota_dir/quota_rules.json" 2>/dev/null)
    [[ "$price_width" =~ ^[0-9]+$ ]] || price_width=0
    if [ "$stale" = 1 ]; then   # no real reset to show: a leftover resets_at only ever says "now" from here on
        statusline_reset_part "$now" "-" 18000 five_part
        statusline_reset_part "$now" "-" 604800 week_part
    else
        statusline_reset_part "$now" "$r5" 18000 five_part
        statusline_reset_part "$now" "$r7" 604800 week_part
    fi
    # the monthly billing, over a 30-day period: from the stated billing day, never from the reading, so it shows on a
    # stale row too (the user, 2026-12-21: a's row gray after its login expired, its billing "--" for no reason)
    statusline_reset_part "$now" "${bill_ts:--}" 2592000 bill_part
    printf '%s%s#[default]  %s  %s  %sResets: %s%s, %s%s, %s' \
        "$([ "$stale" = 1 ] && echo "$STATUSLINE_GRAY_4" || echo '#[fg=brightwhite,bold]')" \
        "$(printf '%s' "$name" | tr '[:lower:]' '[:upper:]')" "$(meter 5h "$p5" "$r5" "$stale")" "$(meter 7d "$p7" "$r7" "$stale")" \
        "$STATUSLINE_GRAY_4" "$(pad 3 "$five_part")" "$STATUSLINE_GRAY_4" "$(pad 3 "$week_part")" "$STATUSLINE_GRAY_4" \
        "$(pad 3 "$bill_part")"
    [ "$price_width" -gt 0 ] && printf ' %s%s%s' "$STATUSLINE_GRAY_4" \
        "$(pad "$price_width" "${price:+($price)}")" "$STATUSLINE_RESET"
    printf ' \n'
}

case "${1:-}" in
    machine) machine ;;
    other-machine) other_machine ;;
    quota-row) [[ "${2:-}" =~ ^[1-9][0-9]*$ ]] && quota_row "$2" ;;
    *) echo "usage: $0 machine | other-machine | quota-row N" >&2; exit 2 ;;
esac
