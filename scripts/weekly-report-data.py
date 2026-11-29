#!/usr/bin/env python3
# formats the data-driven sections of the weekly report email.
# usage: weekly-report-data.py disks|smart|typing|bluetooth|battery|perf|boots
import csv
import json
import os
import subprocess
import sqlite3
import sys
import time
from collections import Counter, defaultdict
from pathlib import Path

DISKS_JSON = "/home/richard/dashboard/data/disks.json"
SMART_JSON = "/home/richard/dashboard/data/smartctl.json"
SMART_HISTORY_CSV = "/home/richard/sys/trackers/smart-history.csv"
TYPING_DB = "/home/richard/sys/trackers/keylog/typing.sqlite"
BT_CSV = "/home/richard/sys/trackers/bluetooth.csv"
BT_POLL_SEC = 120
TEMP_CSV = "/home/richard/sys/trackers/temp.csv"
BATCAP_CSV = "/home/richard/sys/trackers/battery-capacity.csv"
UPOWER_RATE_CSV = "/home/richard/sys/trackers/upower-rate.csv"

NOW = time.time()
WEEK = 7 * 86400
THIS_WEEK = (NOW - WEEK, NOW)
PREV_WEEK = (NOW - 2 * WEEK, NOW - WEEK)


def kfmt(n):
    return f"{n // 1000}k" if n >= 1000 else str(n)


def pct_used(d):
    return round(d["used"] / d["total"] * 100) if d.get("total") else None


def gib(n):
    return n / 2**30


def disks():
    try:
        data = json.load(open(DISKS_JSON, encoding="utf-8"))
    except (OSError, ValueError) as e:
        print(f"disk data unavailable ({e})")
        return
    for name, d in data.get("local", {}).items():
        tag = "" if d.get("mounted") else " (unmounted, last known)"
        if not d.get("total"):
            print(f"{name}: never seen")
            continue
        print(f"{name}: {pct_used(d)}% ({gib(d['free']):.0f}G free){tag}")
    for name, d in data.get("remote", {}).items():
        print(f"{name}: {pct_used(d)}% used")


def smart():
    try:
        data = json.load(open(SMART_JSON, encoding="utf-8"))
    except (OSError, ValueError) as e:
        print(f"smartctl data unavailable ({e})")
        return
    log = data.get("nvme_smart_health_information_log", {})
    used_pct = log.get("percentage_used")
    hours = log.get("power_on_hours")
    errors = log.get("media_errors", 0)
    spare = log.get("available_spare")
    unsafe = log.get("unsafe_shutdowns")
    print(f"nvme: {used_pct}% endurance used, {hours} power-on hours, {errors} media errors")
    print(f"nvme: available spare {spare}%, {unsafe} unsafe shutdowns (lifetime)")

    # weekly deltas from smart-history.csv (ssd/hdd skipped entirely - both
    # are USB enclosures whose bridge chips don't forward SMART passthrough,
    # confirmed via smartctl -d sat -T permissive on both, so there's no
    # history to report for them)
    try:
        rows = list(csv.reader(open(SMART_HISTORY_CSV, encoding="utf-8")))
    except OSError:
        rows = []
    if len(rows) < 2:
        print("data written/read this week: n/a (just started logging)")
        return

    import datetime
    def closest_to(days_ago):
        target = datetime.date.today() - datetime.timedelta(days=days_ago)
        best = min(rows, key=lambda r: abs((datetime.date.fromisoformat(r[0]) - target).days))
        return best if abs((datetime.date.fromisoformat(best[0]) - target).days) <= 3 else None

    latest = rows[-1]
    week_ago = closest_to(7)
    two_weeks_ago = closest_to(14)

    def units_to_gb(units):
        return units * 512000 / 1e9

    if week_ago:
        written_delta = units_to_gb(int(latest[1]) - int(week_ago[1]))
        read_delta = units_to_gb(int(latest[2]) - int(week_ago[2]))
        unsafe_delta = int(latest[3]) - int(week_ago[3])
        line = f"data written this week: {written_delta:.1f}GB, read: {read_delta:.1f}GB"
        if two_weeks_ago:
            pw_written = units_to_gb(int(week_ago[1]) - int(two_weeks_ago[1]))
            pw_read = units_to_gb(int(week_ago[2]) - int(two_weeks_ago[2]))
            line += f" (prev wk: {pw_written:.1f}GB written, {pw_read:.1f}GB read)"
        print(line)
        print(f"unsafe shutdowns this week: {unsafe_delta}")
    else:
        print("data written/read this week: n/a (not enough history yet)")


def clean_key(name):
    return name[4:] if name.startswith("KEY_") else name


def wpm(downs):
    if len(downs) < 2:
        return 0.0
    downs = sorted(downs)
    gaps = [b - a for a, b in zip(downs, downs[1:])]
    active = sum(g for g in gaps if g <= 2.0)
    if active <= 0:
        return 0.0
    return (len(downs) / 5.0) / (active / 60.0)


def typing_window(rows):
    key_downs = []
    backspace_n = delete_n = total = 0
    for ts, kind, a, b in rows:
        if kind == "key" and b == "down":
            total += 1
            key_downs.append(ts)
            k = clean_key(a)
            if k == "BACKSPACE":
                backspace_n += 1
            elif k == "DELETE":
                delete_n += 1
    err_pct = (backspace_n + delete_n) / total * 100 if total else 0.0
    return total, wpm(key_downs), err_pct


def typing():
    try:
        con = sqlite3.connect(TYPING_DB)
        rows = con.execute(
            "SELECT ts, kind, a, b FROM events WHERE ts >= ? ORDER BY ts", (PREV_WEEK[0],)
        ).fetchall()
        con.close()
    except sqlite3.Error as e:
        print(f"keylog data unavailable ({e})")
        return

    this_rows = [r for r in rows if r[0] >= THIS_WEEK[0]]
    prev_rows = [r for r in rows if PREV_WEEK[0] <= r[0] < PREV_WEEK[1]]
    t_total, t_wpm, t_err = typing_window(this_rows)
    p_total, p_wpm, p_err = typing_window(prev_rows)

    if t_total == 0:
        print("no typing activity recorded this week")
        return
    print(f"{kfmt(t_total)} keypresses, mean {t_wpm:.1f} WPM (prev wk: {kfmt(p_total)}, {p_wpm:.1f} WPM)")
    print(f"error rate (backspace/del): {t_err:.1f}% (prev wk: {p_err:.1f}%)")


def bluetooth():
    hours_this = defaultdict(float)
    hours_prev = defaultdict(float)
    names = {}
    try:
        with open(BT_CSV, encoding="utf-8") as f:
            for row in csv.reader(f, delimiter=";"):
                if not row:
                    continue
                ts, device = row
                ts = int(ts)
                mac, name = device.split("|", 1)
                names[mac] = name
                if THIS_WEEK[0] <= ts < THIS_WEEK[1]:
                    hours_this[mac] += BT_POLL_SEC / 3600
                elif PREV_WEEK[0] <= ts < PREV_WEEK[1]:
                    hours_prev[mac] += BT_POLL_SEC / 3600
    except OSError as e:
        print(f"bluetooth data unavailable ({e})")
        return

    if not hours_this and not hours_prev:
        print("no bluetooth activity logged")
        return
    for mac in sorted(set(hours_this) | set(hours_prev), key=lambda m: -hours_this.get(m, 0)):
        h_this = hours_this.get(mac, 0)
        h_prev = hours_prev.get(mac, 0)
        avg_day = h_this / 7
        print(
            f"{names.get(mac, mac)}: {h_this:.1f}h this week (avg {avg_day:.1f}h/day), "
            f"{h_prev:.1f}h prev week"
        )


def battery():
    # current full-capacity reading, live from upower
    try:
        bat = subprocess.run(
            ["upower", "-e"], capture_output=True, text=True, timeout=10
        ).stdout.strip().splitlines()
        bat_path = next((b for b in bat if "BAT" in b), None)
        info = subprocess.run(
            ["upower", "-i", bat_path], capture_output=True, text=True, timeout=10,
            env={**os.environ, "LC_ALL": "C"},
        ).stdout if bat_path else ""
    except (subprocess.SubprocessError, OSError) as e:
        info = ""
        print(f"upower unavailable ({e})")

    def grab(pattern):
        import re
        m = re.search(pattern, info, re.MULTILINE)
        return float(m.group(1)) if m else None

    full = grab(r"energy-full:\s*([0-9.]+)")
    design = grab(r"energy-full-design:\s*([0-9.]+)")
    cap_pct = grab(r"^\s*capacity:\s*([0-9.]+)", )
    if full and design:
        print(f"full capacity: {full:.1f}Wh / {design:.1f}Wh design ({cap_pct:.1f}%)")
    else:
        print("full capacity: unavailable")

    # vs ~7 days ago, from our own daily snapshot log
    try:
        rows = list(csv.reader(open(BATCAP_CSV, encoding="utf-8")))
    except OSError:
        rows = []
    if len(rows) >= 2:
        import datetime
        target = datetime.date.today() - datetime.timedelta(days=7)
        best = min(rows, key=lambda r: abs((datetime.date.fromisoformat(r[0]) - target).days))
        if abs((datetime.date.fromisoformat(best[0]) - target).days) <= 2:
            prev_pct = float(best[3])
            delta = cap_pct - prev_pct if cap_pct else None
            sign = "+" if delta and delta >= 0 else ""
            print(f"  prev week ({best[0]}): {prev_pct:.1f}% ({sign}{delta:.2f}pp)" if delta is not None else "")
        else:
            print("  prev week: no snapshot close enough to 7 days ago yet")
    else:
        print("  prev week: n/a (just started logging)")

    # discharge draw rate, this week vs previous week
    this_rates, prev_rates = [], []
    try:
        with open(UPOWER_RATE_CSV, encoding="utf-8") as f:
            for row in csv.reader(f):
                if len(row) != 3:
                    continue
                ts, value, state = row
                if state != "discharging":
                    continue
                ts, value = int(ts), float(value)
                if THIS_WEEK[0] <= ts < THIS_WEEK[1]:
                    this_rates.append(value)
                elif PREV_WEEK[0] <= ts < PREV_WEEK[1]:
                    prev_rates.append(value)
    except OSError:
        pass

    if this_rates:
        avg_this = sum(this_rates) / len(this_rates)
        if prev_rates:
            avg_prev = sum(prev_rates) / len(prev_rates)
            print(f"avg draw rate while discharging: {avg_this:.1f}W (prev wk: {avg_prev:.1f}W)")
        else:
            print(f"avg draw rate while discharging: {avg_this:.1f}W (prev wk: n/a, not enough history yet)")
    else:
        print("avg draw rate while discharging: n/a (no discharge samples logged this week)")


def perf():
    # temp/cpu/mem/swap all come from temp-logger.sh's 5min samples now -
    # sysstat doesn't track this system's zram swap at all, so it's not
    # used here even for cpu/mem (one consistent source is simpler).
    # old rows (before cpu/mem/swap were added) only have 2 columns -
    # handled gracefully, just contribute to temp only.
    def window_series(lo, hi):
        temp, cpu, mem, swap = [], [], [], []
        try:
            with open(TEMP_CSV, encoding="utf-8") as f:
                for line in f:
                    parts = line.strip().split(",")
                    if len(parts) < 2:
                        continue
                    ts = int(parts[0])
                    if not (lo <= ts < hi):
                        continue
                    temp.append(float(parts[1]))
                    if len(parts) >= 5:
                        if parts[2]:
                            cpu.append(float(parts[2]))
                        mem.append(float(parts[3]))
                        swap.append(float(parts[4]))
        except OSError:
            pass
        return temp, cpu, mem, swap

    t_this, c_this, m_this, s_this = window_series(*THIS_WEEK)
    t_prev, c_prev, m_prev, s_prev = window_series(*PREV_WEEK)

    def fmt(name, this, prev, unit="C"):
        if not this:
            return f"{name}: n/a (just started logging)"
        line = f"{name}: avg {sum(this)/len(this):.0f}{unit}, peak {max(this):.0f}{unit}"
        if prev:
            line += f" (prev wk: avg {sum(prev)/len(prev):.0f}{unit}, peak {max(prev):.0f}{unit})"
        else:
            line += " (prev wk: n/a, just started logging)"
        return line

    print(fmt("temp", t_this, t_prev))
    print(fmt("cpu", c_this, c_prev, unit="%"))
    print(fmt("mem", m_this, m_prev, unit="%"))
    print(fmt("swap", s_this, s_prev, unit="%"))


def generations_and_flake_age():
    import datetime
    try:
        out = subprocess.run(
            ["sudo", "nix-env", "--list-generations", "--profile", "/nix/var/nix/profiles/system"],
            capture_output=True, text=True, timeout=15,
        ).stdout
        gens = []
        for line in out.splitlines():
            parts = line.split()
            if len(parts) >= 3 and parts[0].isdigit():
                gens.append((int(parts[0]), f"{parts[1]} {parts[2]}"))
    except (subprocess.SubprocessError, OSError):
        gens = []

    if gens:
        cur_num, cur_when = gens[-1]
        cur_ts = datetime.datetime.strptime(cur_when, "%Y-%m-%d %H:%M:%S").timestamp()
        age_h = (NOW - cur_ts) / 3600
        print(f"generations: {len(gens)} kept, current (#{cur_num}) is {age_h:.1f}h old")
    else:
        print("generations: unavailable")

    try:
        lock = json.load(open("/home/richard/dotfiles/nix-config/flake.lock", encoding="utf-8"))
        last_mod = lock["nodes"]["nixpkgs"]["locked"]["lastModified"]
        age_d = (NOW - last_mod) / 86400
        print(f"nixpkgs input: {age_d:.1f} days old")
    except (OSError, ValueError, KeyError):
        print("nixpkgs input: unavailable")

    if len(gens) >= 2:
        target = NOW - WEEK
        prev_num, _ = min(gens[:-1], key=lambda g: abs(
            datetime.datetime.strptime(g[1], "%Y-%m-%d %H:%M:%S").timestamp() - target
        ))
        try:
            diff = subprocess.run(
                ["nvd", "diff",
                 f"/nix/var/nix/profiles/system-{prev_num}-link",
                 f"/nix/var/nix/profiles/system-{cur_num}-link"],
                capture_output=True, text=True, timeout=60,
            ).stdout
            print(f"nvd diff (gen #{prev_num} -> #{cur_num}, closest to 7 days ago):")
            for line in diff.splitlines():
                print(f"  {line}")
        except (subprocess.SubprocessError, OSError) as e:
            print(f"nvd diff unavailable ({e})")


def updates():
    generations_and_flake_age()

    try:
        out = subprocess.run(
            ["journalctl", "-u", "nixos-update", "-o", "json", "--since", "-30 days"],
            capture_output=True, text=True, timeout=15,
        ).stdout
        entries = [json.loads(line) for line in out.splitlines() if line.strip()]
    except (subprocess.SubprocessError, OSError, ValueError) as e:
        print(f"update history unavailable ({e})")
        return

    runs = []
    cur = None
    for e in entries:
        msg = e.get("MESSAGE", "")
        ts = int(e["__REALTIME_TIMESTAMP"]) / 1e6
        if isinstance(msg, list):
            continue  # binary/non-utf8 journal field
        if msg.startswith("Starting weekly automated nix flake update"):
            cur = {"start": ts, "end": ts, "timings": [], "ok": None}
            runs.append(cur)
        elif cur is not None:
            cur["end"] = ts
            if msg.startswith("[timing]"):
                cur["timings"].append(msg)
            if msg.startswith("Finished weekly automated nix flake update"):
                cur["ok"] = True
            elif "Failed" in msg or "Main process exited" in msg:
                cur["ok"] = False

    if not runs:
        print("no automated update has run yet")
        return

    try:
        nom_rows = list(csv.reader(open(Path.home() / ".local/state/nix-output-monitor/build-reports.csv")))[1:]
    except OSError:
        nom_rows = []

    import datetime
    for run in runs[-2:]:
        status = "OK" if run["ok"] else ("FAILED" if run["ok"] is False else "unknown (still running?)")
        when = datetime.datetime.fromtimestamp(run["start"]).strftime("%Y-%m-%d %H:%M")
        dur = run["end"] - run["start"]
        print(f"{when}: {status}, took {dur/60:.1f}min")
        for t in run["timings"]:
            print(f"  {t}")
        slow = []
        for row in nom_rows:
            if len(row) != 4:
                continue
            _, name, utc_str, secs = row
            try:
                row_ts = datetime.datetime.strptime(utc_str, "%Y-%m-%d %H:%M:%S").replace(
                    tzinfo=datetime.timezone.utc
                ).timestamp()
            except ValueError:
                continue
            if run["start"] - 60 <= row_ts <= run["end"] + 60:
                slow.append((name, float(secs)))
        slow.sort(key=lambda x: -x[1])
        for name, secs in slow[:3]:
            print(f"  slowest: {name} ({secs:.0f}s)")


def boots():
    try:
        out = subprocess.run(
            ["journalctl", "--list-boots", "-o", "json"], capture_output=True, text=True, timeout=15
        ).stdout
        entries = json.loads(out)
    except (subprocess.SubprocessError, OSError, ValueError) as e:
        print(f"boot history unavailable ({e})")
        return

    def window_stats(lo, hi):
        sessions = []
        for e in entries:
            start = e["first_entry"] / 1e6
            end = e["last_entry"] / 1e6 if e["index"] != 0 else NOW
            if lo <= start < hi:
                sessions.append(end - start)
        return sessions

    this_sessions = window_stats(*THIS_WEEK)
    prev_sessions = window_stats(*PREV_WEEK)

    def fmt_hours(seconds):
        return f"{seconds/3600:.1f}h"

    if not this_sessions:
        print("no boots this week")
        return
    avg_this = sum(this_sessions) / len(this_sessions)
    total_this = sum(this_sessions)
    print(f"boots: {len(this_sessions)} (prev wk: {len(prev_sessions)})")
    if prev_sessions:
        avg_prev = sum(prev_sessions) / len(prev_sessions)
        total_prev = sum(prev_sessions)
        print(f"avg session: {fmt_hours(avg_this)} (prev wk: {fmt_hours(avg_prev)})")
        print(f"total uptime: {fmt_hours(total_this)} (prev wk: {fmt_hours(total_prev)})")
    else:
        print(f"avg session: {fmt_hours(avg_this)} (prev wk: n/a)")
        print(f"total uptime: {fmt_hours(total_this)} (prev wk: n/a)")


if __name__ == "__main__":
    {
        "disks": disks,
        "smart": smart,
        "typing": typing,
        "bluetooth": bluetooth,
        "battery": battery,
        "perf": perf,
        "boots": boots,
        "updates": updates,
    }.get(
        sys.argv[1] if len(sys.argv) > 1 else "",
        lambda: print("usage: disks|smart|typing|bluetooth|battery|perf|boots|updates"),
    )()
