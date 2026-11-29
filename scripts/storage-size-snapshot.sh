#!/usr/bin/env bash
# daily nix-store/.snapshots size snapshot via btdu, not plain du: btdu
# samples actual physical extents and splits credit for a shared (reflinked)
# extent across every path referencing it, so a snapshot that's 99% reflinked
# with live /home doesn't get double-counted the way plain `du` does it (each
# path's logical size, full stop) - that's also why the old plain-du numbers
# looked implausible (100G store + 104G home + 14G docker alone exceeded the
# real ~203G used on the 276G disk).
set -uo pipefail

CSV=/home/richard/sys/trackers/storage-size.csv

human() {
  # $1 is in KiB (btdu --du's unit)
  numfmt --to=iec --suffix=B --from-unit=1024 "$1" 2>/dev/null || echo "n/a"
}

out=$(sudo btdu --auto-mount --headless --max-samples=50000 --du / 2>/dev/null)
store_kib=$(echo "$out" | awk '$2=="//<SINGLE>/<DATA>/nix/store"{print $1}')
snaps_kib=$(echo "$out" | awk '$2=="//<SINGLE>/<DATA>/home/.snapshots"{print $1}')

echo "$(date +%F),$(human "${store_kib:-0}"),$(human "${snaps_kib:-0}")" >>"$CSV"
