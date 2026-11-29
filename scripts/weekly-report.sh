#!/usr/bin/env bash
# weekly status email: system/updates/storage/backups/reliability/bluetooth/
# battery/typing summary.
set -uo pipefail

to="takacsrichard121@gmail.com"
subject="weekly report $(date +%F)"
data="/home/richard/dotfiles/scripts/weekly-report-data.py"

# cached by storage-size-snapshot.sh (daily) - .snapshots du is too slow
# (minutes) to compute live here, so it reads the latest cached row instead.
storage_sizes() {
  local line
  line=$(tail -1 /home/richard/sys/trackers/storage-size.csv 2>/dev/null)
  if [[ -z "$line" ]]; then
    echo "nix store: n/a (just started logging)"
    echo "/home/.snapshots: n/a (just started logging)"
    return
  fi
  IFS=, read -r date store snaps <<<"$line"
  echo "nix store: $store (as of $date, via btdu - dedup/reflink-aware)"
  echo "/home/.snapshots: $snaps (as of $date, via btdu - dedup/reflink-aware)"
}

unit_result() {
  systemctl show "$1" -p Result --value 2>/dev/null
}

next_timer_fire() {
  systemctl show "$1" -p NextElapseUSecRealtime --value 2>/dev/null \
    | sed 's/ UTC$//' | cut -d' ' -f1,2
}

scrub_status() {
  local result next
  result=$(unit_result "btrfs-scrub--.service")
  next=$(next_timer_fire "btrfs-scrub--.timer")
  if [[ -z "$result" ]]; then
    echo "scrub: never run yet (monthly, next: ${next:-unknown})"
  else
    echo "scrub: ${result^^} (monthly, next: ${next:-unknown})"
  fi
}

balance_status() {
  local result next
  result=$(unit_result "btrfs-balance-root.service")
  next=$(next_timer_fire "btrfs-balance-root.timer")
  if [[ -z "$result" ]]; then
    echo "balance: never run yet (1st/15th, next: ${next:-unknown})"
  else
    echo "balance: ${result^^} (1st/15th, next: ${next:-unknown})"
  fi
}

count_done() {
  journalctl -u "$1" --since "-7 days" -o cat 2>/dev/null | grep -c "$2" || true
}

backups_line() {
  local pdrive ssd hdd
  pdrive=$(count_done auto-backup '==> Backup done\.')
  ssd=$(count_done backup-ssd 'Finished restic backup to ssd\.')
  hdd=$(count_done backup-hdd 'Finished restic backup to hdd\.')
  echo "Backups this week: $pdrive to pdrive, $ssd to ssd, $hdd to hdd"
}

failed_units_this_week() {
  # reads what notify-failed-units.sh actually alerted on (genuinely-failed,
  # deduped units), not a raw journal grep - that matched tons of benign
  # transient churn (dbus activation races, pipewire socket blips, etc.)
  # that never shows up in `systemctl --failed` and isn't a real problem.
  local since_epoch
  since_epoch=$(date -d '-7 days' +%s)
  awk -F, -v since="$since_epoch" '$1 >= since {print $2}' \
    /home/richard/sys/trackers/failed-units-log.csv 2>/dev/null | sort -u
}

body=$(cat <<EOF
<b>System</b>
$("$data" boots | sed 's/^/  /')
$(storage_sizes | sed 's/^/  /')
$("$data" disks | sed 's/^/  /')
$("$data" perf | sed 's/^/  /')

<b>Updates (nixos-update.service)</b>
$("$data" updates | sed 's/^/  /')

<b>Storage health</b>
$("$data" smart | sed 's/^/  /')
  $(scrub_status)
  $(balance_status)

<b>$(backups_line)</b>

<b>Reliability</b>
  failed units this week: $(failed_units_this_week | wc -l)
$(failed_units_this_week | sed 's/^/    - /')

<b>Bluetooth (last 7 days)</b>
$("$data" bluetooth | sed 's/^/  /')

<b>Battery health</b>
$("$data" battery | sed 's/^/  /')

<b>Typing (last 7 days)</b>
$("$data" typing | sed 's/^/  /')
EOF
)

{
  echo "Subject: $subject"
  echo "To: $to"
  echo "MIME-Version: 1.0"
  echo "Content-Type: text/html; charset=UTF-8"
  echo
  echo "<pre style=\"font-family:monospace\">"
  echo "$body"
  echo "</pre>"
} | msmtp -a gmail "$to"
