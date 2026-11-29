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
    print(f"nvme: {used_pct}% endurance used, {hours} power-on hours, {errors} media errors")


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
    # temperature: our own 5min logger
    def temp_stats(lo, hi):
        vals = []
        try:
            with open(TEMP_CSV, encoding="utf-8") as f:
                for line in f:
                    ts, t = line.strip().split(",")
                    ts = int(ts)
                    if lo <= ts < hi:
                        vals.append(float(t))
        except OSError:
            pass
        return vals

    t_this = temp_stats(*THIS_WEEK)
    t_prev = temp_stats(*PREV_WEEK)
    if t_this:
        line = f"temp: avg {sum(t_this)/len(t_this):.0f}C, peak {max(t_this):.0f}C"
        if t_prev:
            line += f" (prev wk: avg {sum(t_prev)/len(t_prev):.0f}C, peak {max(t_prev):.0f}C)"
        else:
            line += " (prev wk: n/a, just started logging)"
        print(line)
    else:
        print("temp: n/a (just started logging)")

    # cpu/mem/swap: sysstat, per-day sa files (reused monthly - fine within a
    # 2-week window). needs root to read /var/log/sa.
    def sar_day_stats(day):
        try:
            out = subprocess.run(
                ["sudo", "sadf", "-j", "--", "-u", "-r", "-f", f"/var/log/sa/sa{day:02d}"],
                capture_output=True, text=True, timeout=15,
            ).stdout
            data = json.loads(out)
            stats = data["sysstat"]["hosts"][0]["statistics"]
        except (subprocess.SubprocessError, OSError, ValueError, KeyError, IndexError):
            return [], [], []
        cpu, mem, swap = [], [], []
        for sample in stats:
            if "cpu-load" in sample:
                for c in sample["cpu-load"]:
                    if c.get("cpu") == "all":
                        cpu.append(100 - c["idle"])
            if "memory" in sample:
                m = sample["memory"]
                if m.get("memused-percent") is not None:
                    mem.append(m["memused-percent"])
                if m.get("swpused-percent") is not None:
                    swap.append(m["swpused-percent"])
        return cpu, mem, swap

    def window_stats(lo, hi):
        import datetime
        days = set()
        d = datetime.date.fromtimestamp(lo)
        end = datetime.date.fromtimestamp(hi)
        while d <= end:
            days.add(d.day)
            d += datetime.timedelta(days=1)
        cpu, mem, swap = [], [], []
        for day in days:
            c, m, s = sar_day_stats(day)
            cpu += c
            mem += m
            swap += s
        return cpu, mem, swap

    c_this, m_this, s_this = window_stats(*THIS_WEEK)
    c_prev, m_prev, s_prev = window_stats(*PREV_WEEK)

    def fmt(name, this, prev):
        if not this:
            return f"{name}: n/a (sysstat just enabled, no data yet)"
        line = f"{name}: avg {sum(this)/len(this):.0f}%, peak {max(this):.0f}%"
        if prev:
            line += f" (prev wk: avg {sum(prev)/len(prev):.0f}%, peak {max(prev):.0f}%)"
        else:
            line += " (prev wk: n/a)"
        return line

    print(fmt("cpu", c_this, c_prev))
    print(fmt("mem", m_this, m_prev))
    print(fmt("swap", s_this, s_prev))


def updates():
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
