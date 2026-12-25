#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""硬件监控数据汇总

用法:
    python3 汇总.py                # 最近 7 天
    python3 汇总.py 30             # 最近 30 天
    python3 汇总.py 2026-11-01 2026-11-30   # 指定区间
"""
import csv
import os
import sys
from datetime import date, datetime, timedelta

DATA_DIR = os.path.expanduser("~/Library/Application Support/硬件监控/数据")
WARN_TEMP = 85.0


def parse_range(argv):
    today = date.today()
    if len(argv) == 2:
        return datetime.strptime(argv[0], "%Y-%m-%d").date(), \
               datetime.strptime(argv[1], "%Y-%m-%d").date()
    if len(argv) == 1:
        return today - timedelta(days=int(argv[0]) - 1), today
    return today - timedelta(days=6), today


COLS = ["time", "cpu_temp", "cpu_load", "mem_used_gb",
        "gpu_util", "gpu_mem_gb", "fan1_rpm", "fan2_rpm"]


def load_day(d):
    path = os.path.join(DATA_DIR, f"{d.isoformat()}.csv")
    if not os.path.exists(path):
        return None
    rows = []
    with open(path, newline="", encoding="utf-8") as f:
        lines = f.read().splitlines()
    # 表头可能因历史 bug 缺失，缺失时用固定列名补齐，不能整份跳过
    if not lines:
        return None
    if not lines[0].startswith("time,"):
        lines = [",".join(COLS)] + lines
    for r in csv.DictReader(lines):
        try:
            rows.append({
                "t": datetime.strptime(r["time"], "%Y-%m-%d %H:%M:%S"),
                "temp": float(r["cpu_temp"]),
                "load": float(r["cpu_load"]),
                "mem": float(r["mem_used_gb"]),
                "gpu": float(r["gpu_util"]) if r.get("gpu_util") else None,
                "gpu_mem": float(r["gpu_mem_gb"]),
                "f1": float(r["fan1_rpm"]),
                "f2": float(r["fan2_rpm"]),
                "power": float(r["power_w"]) if r.get("power_w") else None,
            })
        except (ValueError, KeyError, TypeError):
            continue
    return rows or None


def report(d, rows):
    n = len(rows)
    temps = [r["temp"] for r in rows]
    loads = [r["load"] for r in rows]
    mems = [r["mem"] for r in rows]
    fans = [max(r["f1"], r["f2"]) for r in rows]
    gpus = [r["gpu"] for r in rows if r["gpu"] is not None]

    hot = max(rows, key=lambda r: r["temp"])
    busy = max(rows, key=lambda r: r["load"])
    hot_secs = sum(1 for x in temps if x >= WARN_TEMP)

    print(f"{d.isoformat()}   样本 {n} 条（约 {n/3600:.1f} 小时）")
    print(f"  温度   最高 {hot['temp']:.1f}°C（{hot['t']:%H:%M:%S}）   "
          f"平均 {sum(temps)/n:.1f}°C   ≥{WARN_TEMP:.0f}°C 累计 {hot_secs}s")
    print(f"  占用   平均 {sum(loads)/n:.1f}%   峰值 {busy['load']:.0f}%（{busy['t']:%H:%M:%S}）")
    print(f"  内存   {mems[0]:.2f} GB → {mems[-1]:.2f} GB（{mems[-1]-mems[0]:+.2f}）")
    print(f"  风扇   峰值 {max(fans):.0f} RPM   平均 {sum(fans)/n:.0f} RPM")
    if gpus:
        print(f"  GPU    平均 {sum(gpus)/len(gpus):.0f}%   峰值 {max(gpus):.0f}%")
    pwrs = [r["power"] for r in rows if r.get("power") is not None]
    if pwrs:
        print(f"  功耗   平均 {sum(pwrs)/len(pwrs):.1f} W   峰值 {max(pwrs):.1f} W")
    print()


def main():
    if not os.path.isdir(DATA_DIR):
        print(f"还没有数据目录：{DATA_DIR}")
        print("先启动「硬件监控.app」跑一会儿再来。")
        return

    d1, d2 = parse_range(sys.argv[1:])
    print(f"统计区间 {d1} ~ {d2}    数据源 {DATA_DIR}\n")

    allday = []
    cur = d1
    missing = 0
    while cur <= d2:
        rows = load_day(cur)
        if rows:
            report(cur, rows)
            allday.extend(rows)
        else:
            missing += 1
        cur += timedelta(days=1)

    if not allday:
        print("区间内没有数据。")
        return

    n = len(allday)
    temps = [r["temp"] for r in allday]
    loads = [r["load"] for r in allday]
    fans = [max(r["f1"], r["f2"]) for r in allday]
    hot = max(allday, key=lambda r: r["temp"])
    print("=" * 46)
    print(f"合计 {n} 条样本，覆盖 {len({r['t'].date() for r in allday})} 天"
          + (f"，缺失 {missing} 天" if missing else ""))
    print(f"  全程最高温度 {hot['temp']:.1f}°C（{hot['t']}）")
    print(f"  平均温度 {sum(temps)/n:.1f}°C   平均占用 {sum(loads)/n:.1f}%   风扇峰值 {max(fans):.0f} RPM")
    pwrs = [r["power"] for r in allday if r.get("power") is not None]
    if pwrs:
        print(f"  平均功耗 {sum(pwrs)/len(pwrs):.1f} W   峰值 {max(pwrs):.1f} W（{len(pwrs)} 条有功耗样本）")


if __name__ == "__main__":
    main()
