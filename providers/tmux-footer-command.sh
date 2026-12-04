#!/bin/bash
# tmux footer: the parts tmux shows in its 2-line status bar (my-setup's tmux.conf runs this every status-interval).
#   tmux-footer-command.sh machine      -> the machine's name in its statusline colour, 💾 used/total GB, CPU %
#   tmux-footer-command.sh quota-row N  -> the Nth Claude account (by name): "A  5h [bar] x%  7d [bar] y%  Resets: 5h, 7d, billing (price)"
#                                          every field at a fixed width, so the rows line up
# Prints tmux styles (#[fg=...]), not ANSI: format.sh's colour variables are replaced by tmux ones, so the thresholds,
# bars and countdowns are the Claude status line's own.
# Reads: resource-guard's state/now.tsv (memory and CPU, every 5 s; RESOURCE_GUARD_DIR), agent-tracker's
# data/claude/quota_latest.<name>.json and quota_rules.json (AGENT_TRACKER_HOME), this repo's state/host-color/.
# Writes nothing but the host colour cache (statusline_read_host).
set -uo pipefail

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

# meter <label> <pct> <reset_ts>: "5h [bar]  x%", the % padded to 3 so the account rows line up; a window whose reset
# has passed shows 0% (agent-tracker's FOR_READERS.md rule 8); no reading: a dash.
meter() {
    local label="$1" pct="$2" reset="$3" color bar
    if [ -z "$pct" ]; then
        statusline_bar 0 8 "" bar
        printf '%s%s%s [%s] %s   –%s' "$STATUSLINE_GRAY_4" "$label" "$STATUSLINE_RESET" "$bar" "$STATUSLINE_GRAY_4" "$STATUSLINE_RESET"
        return
    fi
    [[ "$reset" =~ ^[0-9]+$ ]] && [ "$reset" -le "$now" ] && pct=0
    statusline_severity_color "$pct" 70 color
    statusline_bar "$pct" 8 "$color" bar
    printf '%s%s%s [%s] %s%3s%%%s' "$color" "$label" "$STATUSLINE_RESET" "$bar" "$color" "$pct" "$STATUSLINE_RESET"
}

# billing_part <reset_ts>: whole days until the monthly billing (the user, 2026-12-03: "21d"), coloured like the
# other resets (statusline_reset_severity_color, over a 30-day period).
billing_part() {
    local reset="$1" remain color
    [[ "$reset" =~ ^[0-9]+$ ]] || { printf '%s--%s' "$STATUSLINE_GRAY_4" "$STATUSLINE_RESET"; return; }
    remain=$((reset - now))
    if [ "$remain" -le 0 ]; then printf '%snow%s' "$STATUSLINE_GREEN" "$STATUSLINE_RESET"; return; fi
    statusline_reset_severity_color "$remain" 2592000 color
    printf '%s%sd%s' "$color" $(( (remain + 43200) / 86400 )) "$STATUSLINE_RESET"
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
        printf '  %s💾 %.1fG/%.1fG  ⚙️  CPU %s%% (%s old)%s\n' "$STATUSLINE_GRAY_4" "$used" "$total" "${cpu%.*}" \
            "$age" "$STATUSLINE_RESET"
        return
    fi
    mem_pct=$(awk -v u="$used" -v t="$total" 'BEGIN { printf "%d", (t > 0 ? u * 100 / t : 0) }')
    statusline_severity_color "$mem_pct" 70 color
    printf '  %s💾 %.1fG/%.1fG%s' "$color" "$used" "$total" "$STATUSLINE_RESET"
    if [[ "$cpu" =~ ^[0-9.]+$ ]]; then
        statusline_severity_color "${cpu%.*}" 70 color
        printf '  %s⚙️  CPU %s%%%s' "$color" "${cpu%.*}" "$STATUSLINE_RESET"
    fi
    printf '\n'
}

# pad <width> <styled text>: spaces before the text up to <width> visible characters (tmux #[...] styles not counted), so
# the countdowns keep one width and the right-aligned rows line up (the user, 2026-12-04: "5h" vs "--", "3d" vs "16d").
pad() {
    local width="$1" text="$2" visible
    visible="$(printf '%s' "$text" | sed 's/#\[[^]]*\]//g')"
    printf '%*s%s' $((width - ${#visible} > 0 ? width - ${#visible} : 0)) '' "$text"
}

quota_row() {
    local n="$1" quota_dir name="" f p5="" r5="" p7="" r7="" bill_ts="" price="" five_part week_part
    quota_dir="${AGENT_TRACKER_HOME:-$HOME/opt/agent-tracker}/data/claude"
    # the Nth account by name (a, b, ...): one row each
    for f in "$quota_dir"/quota_latest.*.json; do
        [ -r "$f" ] || continue
        n=$((n - 1))
        [ "$n" -eq 0 ] && { name="${f##*/quota_latest.}"; name="${name%.json}"; break; }
    done
    [ -n "$name" ] || { printf '\n'; return; }
    read -r p5 r5 p7 r7 < <(jq -r '[.five_hour.used_percentage, .five_hour.resets_at, .seven_day.used_percentage,
        .seven_day.resets_at] | map(if . == null then "-" else (if type == "number" then floor else . end | tostring) end)
        | join(" ")' "$f" 2>/dev/null)
    [ "$p5" = - ] && p5=""; [ "$p7" = - ] && p7=""
    # billing: quota_rules.json's stated day and price ("CHF 85.00" shown as "85 CHF"); null on a machine without it
    read -r bill_ts price < <(jq -r --arg a "$name" '.accounts[$a].billing // {} | "\(.next_ts // "-") \(.price // ""
        | sub("^(?<c>[A-Z]+) (?<n>[0-9]+)(\\.00)?$"; "\(.n) \(.c)"))"' "$quota_dir/quota_rules.json" 2>/dev/null)
    statusline_reset_part "$now" "$r5" 18000 five_part
    statusline_reset_part "$now" "$r7" 604800 week_part
    printf '#[fg=brightwhite,bold]%s#[default]  %s  %s  %sResets: %s%s, %s%s, %s' \
        "$(printf '%s' "$name" | tr '[:lower:]' '[:upper:]')" "$(meter 5h "$p5" "$r5")" "$(meter 7d "$p7" "$r7")" \
        "$STATUSLINE_GRAY_4" "$(pad 3 "$five_part")" "$STATUSLINE_GRAY_4" "$(pad 5 "$week_part")" "$STATUSLINE_GRAY_4" \
        "$(pad 3 "$(billing_part "${bill_ts:--}")")"
    [ -n "${price:-}" ] && printf ' %s(%s)%s' "$STATUSLINE_GRAY_4" "$price" "$STATUSLINE_RESET"
    printf ' \n'
}

case "${1:-}" in
    machine) machine ;;
    quota-row) [[ "${2:-}" =~ ^[1-9][0-9]*$ ]] && quota_row "$2" ;;
    *) echo "usage: $0 machine | quota-row N" >&2; exit 2 ;;
esac
