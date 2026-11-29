#!/usr/bin/env bash
# appends timestamp,max(Tctl,acpitz) to temp.csv every 5min, for the weekly
# report's CPU temp avg/peak section. same temp read as thermal-guard.sh.
set -euo pipefail

CSV=/home/richard/sys/trackers/temp.csv

temp=$(sensors -j 2>/dev/null | jq -r '
    [.["k10temp-pci-00c3"].Tctl.temp1_input?,
     .["acpitz-acpi-0"].temp1.temp1_input?]
    | map(select(type == "number")) | max // empty')

[[ -n "$temp" ]] && echo "$(date +%s),$temp" >>"$CSV"
