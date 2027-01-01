# Hardware Monitor (macOS)

[简体中文](README.md) | **English**

A native Swift + AppKit floating monitor panel for the desktop — 288×350 — with no third-party dependencies. All hardware metrics are read locally (no root required); only the weather badge uses the network (egress-IP geolocation + Open-Meteo, once every 10 minutes, no local data sent).

![expanded 288×350](preview-expanded.png)
![collapsed 268×44](preview-mini.png)

macOS-native look: system fonts (PingFang for Chinese, SF with monospaced digits), semantic colors, 12pt rounded corners, real backdrop blur (`NSVisualEffectView` + `.behindWindow`) with a tunable tint on top for readability. Follows light/dark mode automatically.

## Download

Grab the prebuilt app from [Releases](../../releases/latest) — `hwmon-macos-arm64-v1.0.0.zip`.

- Requires **Apple Silicon** (arm64) and **macOS 13 or later**.
- The app is **not notarized/signed** with a Developer ID: on first launch, right-click the app → **Open**, or run `xattr -dr com.apple.quarantine 硬件监控.app`.
- Or build from source — see [Build](#build).

## Usage

Double-click `硬件监控.app`. It appears in the top-right corner and has no Dock icon.

- **Collapse / expand** — click **⌃** next to the title to shrink the panel to a single 268×44 strip that stays out of the way; click the strip to expand again. The strip shows five readings: GPU / temp / CPU load / memory / power.
- **Transparency** — right-click the panel, four presets (measured backdrop transmittance):

  | Preset | Transmittance |
  |---|---|
  | Clearer | 57.7% |
  | Airy (default) | 43.7% |
  | Standard | 31.0% |
  | Nearly solid | 5.6% |

  Saved to UserDefaults (`glass`) and restored on launch.
- **Weather** — the title row shows `city condition temp°` (e.g. `香港 多云 10°`), fetched at launch and refreshed every 10 minutes. Located by egress IP (ipwho.is); override with `defaults write local.hwmon.mac weatherCity 深圳` and restart. Falls back to the last cached value (30 min) or stays hidden offline.
- **CPU ranking** — click the **占用** (CPU load) block in the expanded panel to open a top-8 process ranking with names and CPU% (bars relative to the top entry), updated every second. Percentages follow Activity Monitor's convention (100% = one core, multi-threaded processes can exceed 100%); the panel's main 占用 figure is the whole-machine total across all cores, so the denominators differ.
- **Network** — bottom row shows `下载 x · 上传 y` (download / upload) from the `en*` physical NICs, computed as a 1-second delta of the 64-bit byte counters; before the first sample it shows `--`.
- **Memory ranking** — in the expanded panel, click the **unified memory** block to switch to a per-process ranking (top 8 processes by physical memory footprint: name + GB, bars relative to the top entry). Click anywhere or **返回** to go back. Refreshes every second, no root.
- **Drag** — drag from anywhere on the panel.
- **Quit** — click the **×** at the top-right (quits the process).
- **Position memory** — reopens where you left it.
- **Single instance** — launching twice does not create a second panel.

## Metrics and data sources

| Metric | Source | Root needed |
|---|---|---|
| CPU temperature | IOHID `PMU tdie1..13`, highest reading | No |
| CPU load | `host_processor_info` delta | No |
| Unified memory used | `host_statistics64` (active + wired + compressed); page size queried at runtime via `host_page_size` (16 KB on Apple Silicon) | No |
| Fan RPM | SMC `F0Ac` / `F1Ac` | No |
| GPU utilization | IORegistry `PerformanceStatistics` → `Device Utilization %` | No |
| GPU memory in use | Same → `In use system memory` — **a slice of unified memory, not separate VRAM** | No |
| System power | SMC `PSTR` (system power); fallback `PDTR` (DC input) on AC; `PPBR` (battery discharge) on battery. Refreshes every second | No |
| Process memory ranking | libproc `proc_listpids` + `proc_pid_rusage`(RUSAGE_INFO_V4) → `ri_phys_footprint`, top 8 | No |
| Weather | Network: ipwho.is (egress IP geolocation) + Open-Meteo `current.temperature_2m` / `weather_code` (WMO code → Chinese text) | No (needs network) |
| Network speed | sysctl `NET_RT_IFLIST2` (`if_msghdr2.ifm_data.ifi_ibytes / ifi_obytes`, `en*` UP interfaces only), 1 s delta | No |
| Process CPU ranking | `proc_pid_rusage` → `ri_user_time + ri_system_time` (mach ticks via `mach_timebase_info`), 1 s delta / Δt | No |
| Per-component (CPU/GPU) power | IOReport `Energy Model` / `powermetrics` | No (IOReport not implemented) |

## Data logging

While running, the app writes **one sample per second**, split into daily files.

- **Location**: `~/Library/Application Support/硬件监控/数据/`
- **Filename**: `2026-11-29.csv` (one per day)
- **Columns**: `time,cpu_temp,cpu_load,mem_used_gb,gpu_util,gpu_mem_gb,fan1_rpm,fan2_rpm,power_w`
  - `power_w` was added on 2026-12-26; earlier rows lack the column (treated as empty, the summary script skips them).
  - If power cannot be read the field is left empty rather than 0.
- **Retention**: 90 days, older files deleted at startup.
- **Size**: ~55 bytes per row, ≈4.5 MB/day, ≈400 MB for three months.
- **Flush policy**: buffered in memory, forced to disk every 60 s; a crash loses at most 60 s of samples.

The red dot in the footer means recording is active.

### Summary script

```bash
python3 汇总.py            # last 7 days
python3 汇总.py 30         # last 30 days
python3 汇总.py 2026-11-01 2026-11-30   # date range
```

Prints per day: peak temperature and when it happened, average temperature, cumulative seconds ≥85 °C, average/peak CPU load, first→last memory, peak fan RPM, GPU utilization, and power when present.

### Notes

- **Recording only happens while the app is running.** Quitting, closing the lid, or sleeping leaves gaps. For an unbroken three-month curve, add the app to Login Items so it runs permanently.
- **No data loss on restart**: files are appended; an existing file for today is continued, never truncated.
- CSV opens in Numbers / Excel or pandas.

## Known limitations

- **Power is system-total only — no CPU/GPU breakdown.** System power comes from SMC `PSTR` (on AC) or `PPBR` (on battery), no root needed. Per-component power needs IOReport `Energy Model` and is not implemented. Values are SMC estimates — good for trends, not a calibrated power meter.
- **Battery-mode power has not been verified on real battery runtime.** The code uses `PPBR`, logic borrowed from the MacPower project; only AC operation was tested on this machine.
- **`PowerTelemetryData.SystemPowerIn` from the battery telemetry refreshes about once per minute** — too coarse, and not used by this app.
- **No separate GPU temperature sensor.** On Apple Silicon CPU and GPU share one die; the `PMU tdev*` sensors return invalid values (-9200) on this machine, so only the CPU die temperature is shown.
- **One memory pool, no "VRAM".** Apple Silicon uses unified memory (64 GB here). The panel shows a single "unified memory" row; the GPU's share is drawn as a blue segment inside that same bar and annotated "GPU x GB · rest y GB" — it is a slice of the total, not an extra pool.
- **Network counts `en*` physical interfaces only** (utun/awdl/lo0 excluded); the rate is the average over the last sampling interval (1 s), not instantaneous.
- **Weather needs the network:** offline it shows the last cache or nothing; the WMO-code → Chinese mapping is hand-written; behind a proxy/VPN the detected city may be the proxy's location.
- **The ranking is partial:** only processes the current user may inspect are listed (about 450 of 689 PIDs on this machine); system/root processes are skipped, so the top 8 do not add up to the total unified memory in use.
- **Temperature is the hottest die sensor**, not one specific core — the max of the 13 `PMU tdie` sensors.

## Differences from the Windows version

The Windows edition uses LibreHardwareMonitor + NVML, giving independent GPU temperature, power and fans. On macOS, Apple does not expose the full SMC, so not every metric can be obtained — the table above lists everything that is actually available without root.

## Build

```bash
./build.sh
```

Compiles `sensors.c` + `main.swift`, generates the icon, and packages `硬件监控.app`.

Requires `clang` and `swiftc` (Xcode Command Line Tools).

```bash
./build.sh install   # also copies the app to /Applications
```

## Files

| File | Purpose |
|---|---|
| `sensors.c` / `sensors.h` | Sensor layer, plain C, no dependencies |
| `main.swift` | UI and interaction, AppKit |
| `icongen.swift` | Icon generator |
| `build.sh` | One-step build |
| `汇总.py` | Daily summary script |
| `硬件监控.app` | Build output (git-ignored) |
