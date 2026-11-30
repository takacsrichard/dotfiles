#!/usr/bin/env bash
# upower hard-caps its own history .dat files at 7 days (not configurable).
# this copies any rows newer than what we've already preserved into our own
# permanent csv, so nothing is lost once upower prunes it. run every 4h.
set -euo pipefail

BAT_ID=K340258-47
TRACKERS=/home/richard/sys/trackers

preserve() {
  local kind=$1 src="/var/lib/upower/history-$1-${BAT_ID}.dat" dst="$TRACKERS/upower-$1.csv"
  local state="$TRACKERS/.upower-$1-last-ts"
  [[ -f "$src" ]] || return 0
  local last=0
  [[ -f "$state" ]] && last=$(cat "$state")
  local new_max=$last
  while read -r ts value extra; do
    [[ "$ts" =~ ^[0-9]+$ ]] || continue
    if ((ts > last)); then
      echo "$ts,${value//,/.},$extra" >>"$dst"
      ((ts > new_max)) && new_max=$ts
    fi
  done <"$src"
  echo "$new_max" >"$state"
}

preserve rate
preserve charge
preserve voltage
preserve time-empty
preserve time-full
