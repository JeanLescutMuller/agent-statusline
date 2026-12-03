#!/bin/bash
# Claude payload adapter and two-line renderer backed by shared lazy caches.
set -uo pipefail

lib_dir="${STATUSLINE_LIB_DIR:-$HOME/opt/agent-statusline/src/statusline}"
source "$lib_dir/cache.sh"
source "$lib_dir/format.sh"
statusline_cache_init

# Optional: the separate agent-tracker project. See README.md's
# "agent-tracker": read here, never written, only to pick the account
# when CLAUDE_ACCOUNT is not set.
quota_dir="${AGENT_TRACKER_HOME:-$HOME/opt/agent-tracker}/data/claude"
# Several Claude accounts (2026-11-19, my-setup's claude-account): a session on account NAME (CLAUDE_ACCOUNT, set by
# the wrapper) shows its own account's file, quota_latest.NAME.json (one file per account since 2026-11-22). Without
# CLAUDE_ACCOUNT (a session started outside the wrapper): the account with the most room left, room = 100 - max(5h %, 7d %)
# (the wrapper's own rule; a tie: the first name; no file: a).
account="${CLAUDE_ACCOUNT:-}"
case "$account" in *[!a-z0-9_-]*) account="" ;; esac
if [ -z "$account" ]; then
    account="$(for room_file in "$quota_dir"/quota_latest.*.json; do
        [ -r "$room_file" ] || continue
        room_name="${room_file##*/quota_latest.}"; room_name="${room_name%.json}"
        jq -r --argjson now "$(date '+%s')" --arg name "$room_name" '
            def pct($w): if ($w | type) != "object" then 0
                elif ($w.resets_at | type) == "number" and $w.resets_at <= $now then 0
                else ($w.used_percentage // 0) end;
            if type == "object" then "\(100 - ([pct(.five_hour), pct(.seven_day)] | max)) \($name)" else empty end' "$room_file" 2>/dev/null
    done | sort -k1,1nr -k2,2 | head -n 1 | cut -d' ' -f2)"
    account="${account:-a}"
fi
now="$(date '+%s')"

payload="$(cat)"

values=()
while IFS= read -r -d '' value; do
    values+=("$value")
done < <(printf '%s' "$payload" | jq -j '
    def text($default): if . == null then $default else tostring end;
    [
        (.model.display_name | text("Claude")),
        (.effort.level | text("")),
        (.cwd | text("?")),
        (.session_id | text("")),
        ((.context_window.used_percentage // 0) | round | tostring)
    ] | .[] | ., "\u0000"
')

model="${values[0]:-Claude}"
effort="${values[1]:-}"
cwd="${values[2]:-?}"
session_id="${values[3]:-}"
context_pct="${values[4]:-0}"
# Quotas, resets and memory are not shown here since 2026-12-03 (the user): my-setup's tmux footer
# (providers/tmux-footer-command.sh) shows them for every account. statusline_common_segments still
# sets them (the Codex provider shows them); they are unused here.
five_pct=""; week_pct=""

model_display="$model"
[ -n "$effort" ] && model_display="$model ($effort)"
account_label="$(printf '%s' "$account" | tr '[:lower:]' '[:upper:]')"

statusline_common_segments

# 🤖 [A] Opus 5.5 (med)  🖥️  BabisNAS:~/dev/infra/my-setup
# 💬 [█░░░░░░░] 13%  🆔 bb2bde5e  🌿 main
# Two spaces after 🖥️: terminals draw it one column wide.
printf '%s\n' "${STATUSLINE_GRAY_1}🤖 ${STATUSLINE_BOLD}[${account_label}]${STATUSLINE_RESET}${STATUSLINE_GRAY_1} ${model_display}${STATUSLINE_RESET}  ${host_color}🖥️  ${STATUSLINE_HOSTNAME}${STATUSLINE_RESET}${STATUSLINE_GRAY_2}:${display_cwd}${STATUSLINE_RESET}"
printf '%s\n' "${context_segment}  ${STATUSLINE_GRAY_4}🆔 ${session_id:0:8}${STATUSLINE_RESET}  ${git_segment#    }"
