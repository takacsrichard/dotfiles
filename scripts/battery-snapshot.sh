#!/usr/bin/env bash
# daily snapshot of battery full-capacity (vs rated design), for the weekly
# report's battery-health section - upower itself only tracks charge level
# over time, not full-capacity degradation, so this is the only way to get
# a week-over-week capacity delta.
set -euo pipefail

CSV=/home/richard/sys/trackers/battery-capacity.csv
bat=$(upower -e | grep -i BAT | head -1)
[[ -z "$bat" ]] && exit 0

info=$(LC_ALL=C upower -i "$bat")
full=$(echo "$info" | grep -oP 'energy-full:\s*\K[0-9.]+')
design=$(echo "$info" | grep -oP 'energy-full-design:\s*\K[0-9.]+')
pct=$(echo "$info" | grep -oP '^\s*capacity:\s*\K[0-9.]+')

[[ -n "$full" && -n "$design" && -n "$pct" ]] && echo "$(date +%F),$full,$design,$pct" >>"$CSV"
