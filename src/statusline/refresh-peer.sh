#!/bin/bash
# refresh-peer.sh <ssh host> <control dir>: the other machine's resource-guard readings, in one ssh call, for the tmux
# footer's other-machine row. Prints its machine name (skill machine-name's snippet, run there), its state/now.tsv,
# a line holding only FS (\034), then its state/disks.tsv. Exit 0 once ssh got there, even if a file is missing
# (the footer then shows the name only); ssh's 255 when it did not (the footer keeps the last reading, aging).
# One kept ssh connection per host (ControlMaster, sockets in <control dir>, kept 120 s after its last use): a
# refresh every 5 s is then one request on an open connection, not a new login. STATUSLINE_PEER_SSH: the ssh to
# run (tests).
set -uo pipefail

host="$1" ctl="$2"
mkdir -p "$ctl" && chmod 700 "$ctl"
# Run by the other machine's login shell (zsh on the Mac, bash on the NAS): POSIX sh only. Its first line is skill
# "machine-name"'s snippet (copy it identically); the name is checked by the footer, not here.
# shellcheck disable=SC2016  # expanded there, not here
remote='m=${JR_MACHINE_NAME:-$(if [ "$(uname)" = Darwin ]; then scutil --get HostName; else cat /etc/hostname; fi 2>/dev/null)} || :
printf "%s\n" "${m%%.*}"
d="${RESOURCE_GUARD_DIR:-$HOME/opt/resource-guard}/state"
cat "$d/now.tsv" 2>/dev/null
printf "\034\n"
cat "$d/disks.tsv" 2>/dev/null
exit 0'
# The socket is named after the host as given (%n: macbook; %h would be its address), not %C's 40-character hash:
# a Unix socket's path has at most 104 bytes on macOS, and ssh adds 17 while making it
# ("/Users/<user>/opt/agent-statusline/state/ssh/<hash>.<17>" is 106). Still too long (an unusual HOME): no kept
# connection, a new login every refresh.
keep=(-o ControlMaster=auto -o "ControlPath=$ctl/%n" -o ControlPersist=120)
[ $((${#ctl} + ${#host} + 18)) -le 100 ] || keep=()
exec "${STATUSLINE_PEER_SSH:-ssh}" -o BatchMode=yes -o ConnectTimeout=3 "${keep[@]}" "$host" "$remote"
