#!/bin/bash
# tmux footer: the parts tmux shows in its 2-line status bar (my-setup's tmux.conf runs this every status-interval).
#   tmux-footer-command.sh machine      -> the machine's name in its statusline colour, 💾 used/total GB, CPU %,
#                                          💽 each disk's available/total GB ("private 8.7G/901G · public 435G/901G";
#                                          one disk: no name)
#   tmux-footer-command.sh quota-row N  -> the Nth Claude account (by name): "A  5h [bar] x%  7d [bar] y%  Resets: 5h, 7d, billing (price)"
#                                          every field at a fixed width, so the rows line up; a reading older than
#                                          QUOTA_STALE_S (no active plan, most likely) grays the whole row and its
#                                          resets read "--" instead of a stuck "now"
# Prints tmux styles (#[fg=...]), not ANSI: format.sh's colour variables are replaced by tmux ones, so the thresholds,
# bars and countdowns are the Claude status line's own.
# Reads: resource-guard's state/now.tsv (memory and CPU, every 5 s) and state/disks.tsv (every 60 s; RESOURCE_GUARD_DIR), agent-tracker's
# data/claude/quota_latest.<name>.json and quota_rules.json (AGENT_TRACKER_HOME), this repo's state/host-color/.
# Writes nothing but the host colour cache (statusline_read_host).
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

# gb <GB>: at most 4 characters: 8.7G, 435G, 1.8T
gb() { awk -v g="$1" 'BEGIN { if (g < 9.95) printf "%.1fG", g; else if (g < 999.5) printf "%.0fG", g; else printf "%.1fT", g / 1024 }'; }

# disks: "  💽 private 8.7G/901G · public 435G/901G", each disk coloured by its % used; one disk: no name; a file older than
# DISK_STALE_S: all gray; missing or empty: nothing
disks() {
    local f="${RESOURCE_GUARD_DIR:-$HOME/opt/resource-guard}/state/disks.tsv" ts name total avail n pct color out="" sep=""
    [ -r "$f" ] || return
    n=$(($(wc -l < "$f") - 1))
    while IFS=$'\t' read -r ts _ name _ total avail; do
        [[ "$ts" =~ ^[0-9]+$ ]] && [[ "$total" =~ ^[0-9.]+$ ]] && [[ "$avail" =~ ^[0-9.]+$ ]] || continue
        if [ $((now - ts)) -gt "$DISK_STALE_S" ]; then
            color="$STATUSLINE_GRAY_4"
        else
            pct=$(awk -v a="$avail" -v t="$total" 'BEGIN { printf "%d", (t > 0 ? 100 - a * 100 / t : 0) }')
            statusline_severity_color "$pct" "$DISK_YELLOW" color
        fi
        [ "$n" -gt 1 ] || name=""
        out="${out}${sep}${color}${name:+$name }$(gb "$avail")/$(gb "$total")${STATUSLINE_RESET}"
        sep=" ${STATUSLINE_GRAY_4}·${STATUSLINE_RESET} "
    done < <(tail -n +2 "$f")
    [ -n "$out" ] && printf '  💽 %s' "$out"
}

machine() {
    local color age ts="" cpu="" total="" used="" mem_pct
    statusline_read_host
    printf '#[fg=colour%s,bold]%s#[default]' "$STATUSLINE_HOST_COLOR" "$STATUSLINE_HOSTNAME"
    { IFS=$'\t' read -r _; IFS=$'\t' read -r ts _ cpu total used _; } \
        2>/dev/null < "${RESOURCE_GUARD_DIR:-$HOME/opt/resource-guard}/state/now.tsv"
    [[ "$ts" =~ ^[0-9]+$ ]] && [[ "$total" =~ ^[0-9.]+$ ]] && [[ "$used" =~ ^[0-9.]+$ ]] || { printf '\n'; return; }
    if [ $((now - ts)) -gt "$STALE_S" ]; then   # stale: gray, no severity colour, and how old
        statusline_format_remaining $((now - ts)) age
        printf '  %s💾 %.1fG/%.1fG  ⚙️  CPU %s%% (%s old)%s' "$STATUSLINE_GRAY_4" "$used" "$total" "${cpu%.*}" \
            "$age" "$STATUSLINE_RESET"
        disks
        printf '\n'
        return
    fi
    mem_pct=$(awk -v u="$used" -v t="$total" 'BEGIN { printf "%d", (t > 0 ? u * 100 / t : 0) }')
    statusline_severity_color "$mem_pct" 70 color
    printf '  %s💾 %.1fG/%.1fG%s' "$color" "$used" "$total" "$STATUSLINE_RESET"
    if [[ "$cpu" =~ ^[0-9.]+$ ]]; then
        statusline_severity_color "${cpu%.*}" 70 color
        printf '  %s⚙️  CPU %s%%%s' "$color" "${cpu%.*}" "$STATUSLINE_RESET"
    fi
    disks
    printf '\n'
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
        statusline_reset_part "$now" "-" 2592000 bill_part
    else
        statusline_reset_part "$now" "$r5" 18000 five_part
        statusline_reset_part "$now" "$r7" 604800 week_part
        statusline_reset_part "$now" "${bill_ts:--}" 2592000 bill_part   # the monthly billing, over a 30-day period
    fi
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
    quota-row) [[ "${2:-}" =~ ^[1-9][0-9]*$ ]] && quota_row "$2" ;;
    *) echo "usage: $0 machine | quota-row N" >&2; exit 2 ;;
esac
