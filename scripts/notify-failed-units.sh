#!/usr/bin/env bash
# emails on newly-failed systemd units, diffed against the last check so a
# stuck-failed unit doesn't spam an email every 5min.
set -euo pipefail

to="takacsrichard121@gmail.com"
state_file="${STATE_DIRECTORY:-/tmp}/last-failed"
log_csv="/home/richard/sys/trackers/failed-units-log.csv"

current=$(systemctl list-units --state=failed --no-legend --plain | awk '{print $1}')
previous=$(cat "$state_file" 2>/dev/null || true)

new=$(comm -23 <(echo "$current" | sort -u) <(echo "$previous" | sort -u) | sed '/^$/d')

if [[ -n "$new" ]]; then
  while read -r unit; do
    [[ -z "$unit" ]] && continue
    echo "$(date +%s),$unit" >>"$log_csv"
  done <<<"$new"
  {
    echo "Subject: [NIXOS] systemd failed: $(echo "$new" | paste -sd, -)"
    echo "To: $to"
    echo
    echo "newly failed units:"
    echo "$new"
    echo
    while read -r unit; do
      [[ -z "$unit" ]] && continue
      echo "--- systemctl status $unit ---"
      systemctl status "$unit" --no-pager -l || true
      echo
    done <<<"$new"
  } | msmtp -a gmail "$to"
fi

echo "$current" >"$state_file"
