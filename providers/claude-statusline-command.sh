#!/bin/bash
# Claude payload adapter and two-line renderer backed by shared lazy caches. No quota, resets or memory here since
# 2026-12-03 (the user): the tmux footer (providers/tmux-footer-command.sh) shows them for every account.
set -uo pipefail

lib_dir="${STATUSLINE_LIB_DIR:-$HOME/opt/agent-statusline/src/statusline}"
source "$lib_dir/cache.sh"
source "$lib_dir/format.sh"
statusline_cache_init

# The account's name, exact, never guessed (the user, 2026-12-04; agent-tracker FOR_READERS rule 19): Claude Code takes
# its login from its config folder, so the name is agent-tracker's accounts.json entry for CLAUDE_CONFIG_DIR (unset:
# ~/.claude); a folder not in it: "?". No accounts.json (a tracker from before 2026-11-19, or none): CLAUDE_ACCOUNT, set
# by my-setup's claude command, else "?". Not a plain name: "?".
accounts_json="${AGENT_TRACKER_HOME:-$HOME/opt/agent-tracker}/data/claude/accounts.json"
if [ -s "$accounts_json" ]; then
    config_dir="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
    while [ "${config_dir%/}" != "$config_dir" ]; do config_dir="${config_dir%/}"; done
    account="$(jq -r --arg d "$config_dir" '.accounts[$d].name // ""' "$accounts_json" 2>/dev/null)"
else
    account="${CLAUDE_ACCOUNT:-}"
fi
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

model_display="$model"
[ -n "$effort" ] && model_display="$model ($effort)"
account_label="$(printf '%s' "$account" | tr '[:lower:]' '[:upper:]')"

git_cache="$STATUSLINE_STATE_DIR/git/cwd${cwd}/status"
statusline_refresh_if_stale "$git_cache" 8 "git-cwd${cwd//\//-}" 3 1 "$now" bash "$lib_dir/refresh-git.sh" "$cwd"
branch="" untracked=0 unstaged=0 staged=0 conflicts=0 ahead=0 behind=0
[ -f "$git_cache" ] && IFS="$STATUSLINE_FIELD_SEPARATOR" \
    read -r branch untracked unstaged staged conflicts ahead behind < "$git_cache"
statusline_git_segment "$branch" "$untracked" "$unstaged" "$staged" "$conflicts" "$ahead" "$behind" git_segment
statusline_read_host
printf -v host_color '\033[38;5;%sm' "$STATUSLINE_HOST_COLOR"
statusline_display_path "$cwd" display_cwd
statusline_meter_segment 💬 "$context_pct" 40 context_segment

# 🤖 [A] Opus 5.5 (med)  🖥️  BabisNAS:~/dev/infra/my-setup
# 💬 [█░░░░░░░] 13%  🆔 bb2bde5e  🌿 main
# Two spaces after 🖥️: terminals draw it one column wide.
printf '%s\n' "${STATUSLINE_GRAY_1}🤖 ${STATUSLINE_BOLD}[${account_label}]${STATUSLINE_RESET}${STATUSLINE_GRAY_1} ${model_display}${STATUSLINE_RESET}  ${host_color}🖥️  ${STATUSLINE_HOSTNAME}${STATUSLINE_RESET}${STATUSLINE_GRAY_2}:${display_cwd}${STATUSLINE_RESET}"
printf '%s\n' "${context_segment}  ${STATUSLINE_GRAY_4}🆔 ${session_id:0:8}${STATUSLINE_RESET}  ${git_segment}"
