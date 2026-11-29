#!/usr/bin/env bash
# appends timestamp,temp,cpu_pct,mem_pct,swap_pct every 5min, for the weekly
# report's System section. temp read same as thermal-guard.sh. cpu% is a
# delta against the previous run's /proc/stat counters (so it reflects the
# ~5min window, not a 1-sample instant). sysstat doesn't track this system's
# zram swap at all, so cpu/mem/swap are sampled here instead of via sar.
set -euo pipefail

CSV=/home/richard/sys/trackers/temp.csv
CPU_STATE=/home/richard/sys/trackers/.cpu-stat-prev

temp=$(sensors -j 2>/dev/null | jq -r '
    [.["k10temp-pci-00c3"].Tctl.temp1_input?,
     .["acpitz-acpi-0"].temp1.temp1_input?]
    | map(select(type == "number")) | max // empty')

read -r _ u n s i io irq si st _ < /proc/stat
total=$((u + n + s + i + io + irq + si + st))
idle=$((i + io))
cpu_pct=""
if [[ -f "$CPU_STATE" ]]; then
  read -r ptotal pidle < "$CPU_STATE"
  dtotal=$((total - ptotal))
  didle=$((idle - pidle))
  ((dtotal > 0)) && cpu_pct=$(awk -v d="$dtotal" -v i="$didle" 'BEGIN{printf "%.1f", (d-i)/d*100}')
fi
echo "$total $idle" >"$CPU_STATE"

mem_total=$(awk '/^MemTotal:/{print $2}' /proc/meminfo)
mem_avail=$(awk '/^MemAvailable:/{print $2}' /proc/meminfo)
mem_pct=$(awk -v t="$mem_total" -v a="$mem_avail" 'BEGIN{printf "%.1f", (t-a)/t*100}')

swap_total=$(awk '/^SwapTotal:/{print $2}' /proc/meminfo)
swap_free=$(awk '/^SwapFree:/{print $2}' /proc/meminfo)
swap_pct=$(awk -v t="$swap_total" -v f="$swap_free" 'BEGIN{print (t>0) ? sprintf("%.1f",(t-f)/t*100) : "0.0"}')

[[ -n "$temp" ]] && echo "$(date +%s),$temp,${cpu_pct:-},$mem_pct,$swap_pct" >>"$CSV"
