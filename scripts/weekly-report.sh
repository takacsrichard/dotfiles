#!/usr/bin/env bash
# weekly status email: system/updates/storage/backups/reliability/bluetooth/
# battery/typing summary.
set -uo pipefail

to="takacsrichard121@gmail.com"
subject="[NIXOS] Weekly Report $(date -d '-6 days' +%F)..$(date +%F)"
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

last_success_age() {
  # journalctl -o short-iso puts an ISO timestamp as the first field, so the
  # last matching line's age is a simple date -d away - no new logging needed.
  local unit=$1 pattern=$2 line ts_str ts_epoch
  line=$(journalctl -u "$unit" -o short-iso --since "-60 days" 2>/dev/null | grep -E "$pattern" | tail -1)
  [[ -z "$line" ]] && { echo "never (no successful run in last 60 days)"; return; }
  ts_str=$(echo "$line" | awk '{print $1}')
  ts_epoch=$(date -d "$ts_str" +%s 2>/dev/null) || { echo "unknown"; return; }
  awk -v d="$(( $(date +%s) - ts_epoch ))" 'BEGIN{printf "%.1fh ago", d/3600}'
}

failures_this_week_for() {
  # reuses failed-units-log.csv (notify-failed-units.sh's own alert log),
  # same genuinely-failed criterion as the Reliability section.
  local unit=$1 since_epoch
  since_epoch=$(date -d '-7 days' +%s)
  awk -F, -v since="$since_epoch" -v u="$unit.service" '$1 >= since && $2 == u' \
    /home/richard/sys/trackers/failed-units-log.csv 2>/dev/null | wc -l
}

backups_section() {
  local pdrive_age ssd_age hdd_age pdrive_fail ssd_fail hdd_fail
  pdrive_age=$(last_success_age auto-backup '==> Backup done\.')
  ssd_age=$(last_success_age backup-ssd 'Finished restic backup to ssd\.')
  hdd_age=$(last_success_age backup-hdd 'Finished restic backup to hdd\.')
  pdrive_fail=$(failures_this_week_for auto-backup)
  ssd_fail=$(failures_this_week_for backup-ssd)
  hdd_fail=$(failures_this_week_for backup-hdd)
  echo "pdrive: last success $pdrive_age, $pdrive_fail failures this week"
  echo "ssd: last success $ssd_age, $ssd_fail failures this week"
  echo "hdd: last success $hdd_age, $hdd_fail failures this week"
  echo "restore/verification test: TODO (no restic check/restore-verify job exists yet)"
}

btrfs_device_stats() {
  sudo btrfs device stats / 2>/dev/null || echo "unavailable"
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
  btrfs device stats:
$(btrfs_device_stats | sed 's/^/    /')

<b>Backups</b>
$(backups_section | sed 's/^/  /')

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
