#!/bin/bash
# Claude payload adapter and two-line renderer backed by shared lazy caches.
set -uo pipefail

lib_dir="${STATUSLINE_LIB_DIR:-$HOME/opt/agent-statusline/src/statusline}"
source "$lib_dir/cache.sh"
source "$lib_dir/format.sh"
statusline_cache_init

# The account's name: CLAUDE_ACCOUNT, set by my-setup's claude command (the selector, claude -p, --account).
# Unset or not a plain name (a session started another way): "?" (the user, 2026-12-03; until then, the account
# with the most room left, read from agent-tracker's quota files).
account="${CLAUDE_ACCOUNT:-}"
case "$account" in ''|*[!a-z0-9_-]*) account="?" ;; esac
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
