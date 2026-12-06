#!/bin/bash
# Shared ANSI styling and segment formatting for the Claude status line
# (providers/claude-statusline-command.sh) and the tmux footer (providers/tmux-footer-command.sh).

STATUSLINE_RESET=$'\033[0m'
STATUSLINE_BOLD=$'\033[1m'
STATUSLINE_GRAY_1=$'\033[97m'
STATUSLINE_GRAY_2=$'\033[37m'
STATUSLINE_GRAY_3=$'\033[38;5;250m'
STATUSLINE_GRAY_4=$'\033[38;5;240m'
STATUSLINE_GREEN=$'\033[32m'
STATUSLINE_YELLOW=$'\033[33m'
STATUSLINE_RED=$'\033[31m'
STATUSLINE_BLUE=$'\033[38;5;39m'
STATUSLINE_CYAN=$'\033[38;5;51m'
STATUSLINE_PURPLE=$'\033[38;5;141m'
STATUSLINE_BAR_EMPTY=$'\033[38;5;238m'

statusline_display_path() {
    local path="$1" output_name="$2" display
    case "$path" in
        "$HOME") display="~" ;;
        "$HOME"/*) display="~${path#"$HOME"}" ;;
        *) display="$path" ;;
    esac
    printf -v "$output_name" '%s' "$display"
}

# statusline_format_remaining - a countdown in seconds in at most 3 characters, the finest unit that fits (the user,
# 2026-12-06: one function for every countdown): minutes under 1 h ("1m".."59m"), hours under 48 h ("1h".."47h"),
# days from then ("2d".."99d"); each rounded to the nearest unit, never "0m".
statusline_format_remaining() {
    local remain="$1" output_name="$2" minutes hours result
    [ "$remain" -lt 0 ] && remain=0
    minutes=$(( (remain + 30) / 60 )); [ "$minutes" -lt 1 ] && minutes=1
    hours=$(( (remain + 1800) / 3600 ))
    if [ "$minutes" -lt 60 ]; then result="${minutes}m"
    elif [ "$hours" -lt 48 ]; then result="${hours}h"
    else result="$(( (remain + 43200) / 86400 ))d"
    fi
    printf -v "$output_name" '%s' "$result"
}

# statusline_reset_severity_color - gray by default, white as a limit's
# reset gets close, green as it gets really close. Thresholds are a
# percentage of the limit's own period (not an absolute time), so the same
# 15%/5% rule gives sensible absolute cutoffs for both a 5h and a 7d limit.
statusline_reset_severity_color() {
    local remain="$1" period="$2" output_name="$3"
    local ratio_pct selected_color
    [ "$remain" -lt 0 ] && remain=0
    if [ "$period" -le 0 ]; then
        selected_color="$STATUSLINE_GRAY_4"
    else
        ratio_pct=$(( remain * 100 / period ))
        if [ "$ratio_pct" -le 5 ]; then selected_color="$STATUSLINE_GREEN"
        elif [ "$ratio_pct" -le 15 ]; then selected_color="$STATUSLINE_GRAY_1"
        else selected_color="$STATUSLINE_GRAY_4"
        fi
    fi
    printf -v "$output_name" '%s' "$selected_color"
}

# statusline_reset_part - one "<color>4h</>" countdown (the tmux footer's quota rows).
# period is the limit's own window in seconds (18000 for 5h, 604800 for 7d),
# used only to scale statusline_reset_severity_color's thresholds.
statusline_reset_part() {
    local now="$1" reset="$2" period="$3" output_name="$4"
    local remain color text
    if ! [[ "$reset" =~ ^[0-9]+$ ]]; then
        printf -v "$output_name" '%s' "${STATUSLINE_GRAY_4}--${STATUSLINE_RESET}"
        return
    fi
    remain=$((reset - now))
    if [ "$remain" -le 0 ]; then
        color="$STATUSLINE_GREEN"
        text="now"
    else
        statusline_reset_severity_color "$remain" "$period" color
        statusline_format_remaining "$remain" text
    fi
    printf -v "$output_name" '%s' "${color}${text}${STATUSLINE_RESET}"
}

statusline_severity_color() {
    local pct="$1" yellow_threshold="${2:-70}" output_name="$3" selected_color
    if [ "$pct" -ge 90 ]; then selected_color="$STATUSLINE_RED"
    elif [ "$pct" -ge "$yellow_threshold" ]; then selected_color="$STATUSLINE_YELLOW"
    else selected_color="$STATUSLINE_GREEN"
    fi
    printf -v "$output_name" '%s' "$selected_color"
}

statusline_bar() {
    local pct="$1" width="$2" color="$3" output_name="$4"
    local filled empty fill pad result
    filled=$(((pct * width + 50) / 100))
    [ "$filled" -gt "$width" ] && filled="$width"
    empty=$((width - filled))
    printf -v fill '%*s' "$filled" ''
    printf -v pad '%*s' "$empty" ''
    result="${color}${fill// /█}${STATUSLINE_BAR_EMPTY}${pad// /░}${STATUSLINE_RESET}"
    printf -v "$output_name" '%s' "$result"
}

# statusline_meter_segment <label> <pct> <yellow_threshold> <output_name> -
# "label [bar] pct%", colored by severity; a dash when pct is empty (no
# reading anywhere), never a made-up 0%.
statusline_meter_segment() {
    local label="$1" pct="$2" yellow_threshold="$3" output_name="$4" color bar
    if [ -z "$pct" ]; then
        statusline_bar 0 8 "" bar
        printf -v "$output_name" '%s' "${STATUSLINE_GRAY_4}${label}${STATUSLINE_RESET} [${bar}] ${STATUSLINE_GRAY_4}–${STATUSLINE_RESET}"
        return
    fi
    statusline_severity_color "$pct" "$yellow_threshold" color
    statusline_bar "$pct" 8 "$color" bar
    printf -v "$output_name" '%s' "${color}${label}${STATUSLINE_RESET} [${bar}] ${color}${pct}%${STATUSLINE_RESET}"
}

statusline_git_segment() {
    local branch="$1" untracked="$2" unstaged="$3" staged="$4"
    local conflicts="$5" ahead="$6" behind="$7" output_name="$8"
    local working="" sync="" conflict="" result

    [ -n "$branch" ] || { printf -v "$output_name" '%s' ''; return; }
    [ "$untracked" -gt 0 ] && working="${working}${working:+ }${STATUSLINE_CYAN}?${untracked}${STATUSLINE_GRAY_3}"
    [ "$unstaged" -gt 0 ] && working="${working}${working:+ }!${unstaged}"
    [ "$staged" -gt 0 ] && working="${working}${working:+ }${STATUSLINE_BLUE}✚${staged}${STATUSLINE_GRAY_3}"
    [ -n "$working" ] && working=" (${working})"
    [ "$ahead" -gt 0 ] && sync="${sync}⇡${ahead}"
    [ "$behind" -gt 0 ] && sync="${sync}⇣${behind}"
    [ -n "$sync" ] && sync=" ${STATUSLINE_PURPLE}${sync}${STATUSLINE_GRAY_3}"
    [ "$conflicts" -gt 0 ] && conflict=" ${STATUSLINE_RED}(✖${conflicts})${STATUSLINE_GRAY_3}"
    result="${STATUSLINE_GRAY_3}🌿 ${branch}${working}${sync}${conflict}${STATUSLINE_RESET}"
    printf -v "$output_name" '%s' "$result"
}
