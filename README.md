# 硬件监控（macOS 版）

**简体中文** | [English](README.en.md)

原生 Swift + AppKit 实现的桌面悬浮监控面板，288×350，无第三方依赖。硬件数据全部本机读取；只有天气会联网（按出口 IP 定位 + Open-Meteo 取当前天气，每 10 分钟一次，不发送本机数据）。

![展开态 288×350](preview-expanded.png)
![收起态 268×44](preview-mini.png)

## 下载

不想自己编译：到 [Releases](../../releases/latest) 下载 `hwmon-macos-arm64-v1.0.0.zip`，解压得到 `硬件监控.app`，拖进「应用程序」即可。

- 需要 **Apple Silicon**（arm64）和 **macOS 13 及以上**
- 没有开发者签名：第一次打开要**右键 → 打开**，或先执行 `xattr -dr com.apple.quarantine 硬件监控.app`
- 也可以从源码构建，见文末「重新构建」

界面走 macOS 原生风格：系统字体（中文苹方、数字等宽 SF）、语义色、圆角 12pt，底子是真实毛玻璃（`NSVisualEffectView` + `.behindWindow`，会模糊背后的桌面），上面压一层可调不透明度的底色保证可读性，跟随系统浅色/深色模式自动切换。

## 启动

双击 `硬件监控.app`。启动后出现在屏幕右上角，无 Dock 图标。

- **收起/展开**：点标题右侧的 **⌃** 收成一条 268×44 的小窗（只占一行，不挡操作）；在小窗上点一下即可展开。小窗一行显示 5 项：GPU 占用 / 温度 / 占用 / 内存 / 功耗
- **透明度**：在面板上**右键**，可选四档。实测透光率（背景明暗能透过来的比例）：

  | 档位 | 透光率 |
  |---|---|
  | 更透 | 57.7% |
  | 通透（默认） | 43.7% |
  | 标准 | 31.0% |
  | 接近实心 | 5.6% |

  选择记在 UserDefaults `glass`，重启保持。
- **天气**：标题右侧显示「城市 天气 温度°」（如 `香港 多云 10°`），启动时取一次、之后每 10 分钟刷新。默认按出口 IP 定位（ipwho.is）；城市不准可用 `defaults write local.hwmon.mac weatherCity 深圳` 后重启，按中文城市名重新定位（会自动消歧到城市级：`长春` 补成 `长春市`，不会匹配到同名村庄）。取不到时显示上次缓存（30 分钟内）或不显示，不影响其他功能
- **CPU 排行**：展开态点「占用」这一块 → 切到「CPU 占用：Top 8 进程（名称 + %，条长相对榜首）」；每秒差分一次；**% 按单核 100% 口径**（同活动监视器，多线程可超 100%，但面板顶部「占用」是全机 18 核合计，两者分母不同）；读不到的 root/系统进程不计
- **网络**：底部一行「下载 … · 上传 …」，按秒统计 `en*` 物理网卡收发（VPN 隧道流量已含在 en0，不重复算）；首次采样前显示 `--`，空闲时系统后台会有几 KB/s 属正常
- **内存排行**：展开态点「统一内存」这一块 → 切到内存排行（占用最大的 8 个进程：名称 + GB，条长相对榜首）；点任意处或「返回」回主面板。每秒刷新，不用 root。进程名尽量走中文本地化：微信、访达取系统名；Electron 主进程显示为其 .app 名（如 WorkBuddy）；Helper 显示为「WorkBuddy 渲染进程」「… GPU 进程」；无中文名的命令行工具（python3.13、editor_sdk）保留原名
- **拖动**：按住面板任意位置拖
- **关闭**：点右上角 ×（直接退出进程，不是隐藏）
- **位置记忆**：下次启动回到上次的位置
- **单实例**：重复双击不会开出第二个面板

## 显示内容与数据来源

| 指标 | 来源 | 需要 root |
|---|---|---|
| CPU 温度 | IOHID `PMU tdie1..13`，取最高值 | 否 |
| CPU 占用 | `host_processor_info` 差分 | 否 |
| 统一内存已用 | `host_statistics64`（active + wired + compressed），页大小用 `host_page_size` **运行时读取**（M 系列是 16KB） | 否 |
| 风扇转速 | SMC `F0Ac` / `F1Ac` | 否 |
| GPU 占用 | IORegistry `PerformanceStatistics` → `Device Utilization %` | 否 |
| GPU 占用内存 | 同上 → `In use system memory`，**是统一内存里的一块，不是独立显存** | 否 |
| 整机功耗 | SMC `PSTR`（系统功耗）；接电源时兜底 `PDTR`（DC 输入），电池供电时用 `PPBR`（电池放电功率）。1 秒刷新 | 否 |
| 进程内存排行 | libproc `proc_listpids` + `proc_pid_rusage`(RUSAGE_INFO_V4) → `ri_phys_footprint`，取最大的 8 个 | 否 |
| 天气 | 联网：ipwho.is 按出口 IP 定位（仅此一次请求）；Open-Meteo `current.temperature_2m` / `weather_code`（WMO 码转中文） | 否（需联网） |
| 网络速率 | sysctl `NET_RT_IFLIST2`（`if_msghdr2.ifm_data.ifi_ibytes / ifi_obytes`，仅 `en*` 且 UP 的接口），逐秒差分 | 否 |
| 进程 CPU 排行 | `proc_pid_rusage` → `ri_user_time + ri_system_time`（mach tick，经 `mach_timebase_info` 换算），逐秒差分 / Δt | 否 |
| CPU/GPU 分项功耗 | IOReport `Energy Model` / `powermetrics` | 否（IOReport 未实现）|


## 数据记录

程序运行期间**每秒写一条**记录，按天分文件。

- **位置**：`~/Library/Application Support/硬件监控/数据/`
- **文件名**：`2026-11-29.csv`（一天一个）
- **格式**：`time,cpu_temp,cpu_load,mem_used_gb,gpu_util,gpu_mem_gb,fan1_rpm,fan2_rpm,power_w`
  - `power_w` 从 **2026-12-26** 起才有；更早的行没有这一列，读出来是空值（汇总脚本会自动跳过）。
  - 读不到功耗时该字段留空，不写 0。
- **保留**：90 天，启动时自动删除更早的文件
- **占用**：单条约 55 字节，一天约 4.5 MB，三个月约 400 MB
- **写盘策略**：每秒写入内存缓冲，每 60 秒强制落盘一次。程序崩溃最多丢 60 秒数据

页脚的红点表示正在记录。

### 汇总脚本

```bash
python3 汇总.py            # 最近 7 天
python3 汇总.py 30         # 最近 30 天
python3 汇总.py 2026-11-01 2026-11-30   # 指定区间
```

输出每天的：最高温度及发生时刻、平均温度、≥85°C 累计时长、平均/峰值 CPU 占用、内存首尾变化、风扇峰值、GPU 占用。

### 注意事项

- **只在程序运行时记录**。退出程序、笔记本合盖休眠期间都没有数据，会出现缺口。想要连续三个月的完整曲线，得把程序加进登录项让它常驻。
- **重启不丢当天数据**：文件按天追加，启动时若当天文件已存在则续写，不会覆盖。
- **内存列历史偏差已修正**：2026-12-07 22:14 之前（8 个文件、410,080 行）的 `mem_used_gb` 原本是真实值的 1/4，原因是当时代码把页大小写死成 4096（M 系列实际是 16384）。已于 **2026-12-07 22:31** 整列乘 4 修正，修正后全库连续、无断层。原始文件备份在 `~/Library/Application Support/硬件监控/数据_备份_20261207_2230/`；数据目录里的 `.mem_fix_20261207.done` 是防重复修正的标记，不要删除前请勿重跑修正脚本。
- CSV 可以直接用 Numbers / Excel 打开，也可以喂给 pandas。

## 已知限制

- **功耗只有整机总功耗，没有 CPU/GPU 分项**。整机功耗取 SMC `PSTR`（接电源）或 `PPBR`（电池供电），不需要 root。分项要 IOReport `Energy Model`，未实现。数值是 SMC 的估算，适合看趋势，不能当校准过的功率计。
- **拔电时功耗数值未在电池状态下实测验证过**（代码按 `PPBR` 取电池放电功率，逻辑来自开源项目 MacPower，本机只验证过插电状态）。
- **电池遥测 `PowerTelemetryData.SystemPowerIn` 的刷新周期约 60 秒**，比 SMC 慢得多，本程序没用它。
- **GPU 温度没有独立传感器**。Apple Silicon 的 CPU 与 GPU 在同一块 die 上，`PMU tdev*` 系列在本机返回无效值（-9200），所以只显示 CPU die 温度。
- **内存只有一块，没有"显存"**。Apple Silicon 是统一内存架构，CPU 和 GPU 共用同一组物理内存（本机 64GB）。所以面板只列一条「统一内存」，GPU 占用以蓝色分段画在这条里，下面再标「GPU x GB · 其余 y GB」——GPU 那部分是总量里的切片，不是额外的池子。
- **网络只统计 en\* 物理网卡**：utun/awdl/lo0 等虚拟接口不计；速率是相邻两次采样的平均（1 秒），不是瞬时值；接口切换（Wi-Fi→有线）时会有一秒的跳变。
- **天气需要联网**：离线时显示上次缓存或留空；WMO 天气码到中文是自定义映射（晴/多云/阴/小雨/雷阵雨…）。出口 IP 在代理/VPN 后时定位到的可能是代理机房城市。
- **内存排行读不全**。只能读到当前用户有权限的进程（本机实测 689 个进程里约 450 个可读），系统/root 进程会被跳过，所以 8 项之和小于「统一内存已用」。
- **温度取的是 die 最高值**，不是某个特定核心。13 个传感器里挑最大的那个，最能反映热点。

## 与 Windows 版的差别

Windows 版走 LibreHardwareMonitor + NVML，能拿到 GPU 独立温度、功耗、风扇。macOS 这边受限于苹果不开放 SMC 全量访问，同样的项拿不全——上面表格就是实际能拿到的全部。

## 重新构建

```bash
./build.sh
```

会重新编译 `sensors.c` + `main.swift`，生成图标，并打包成 `硬件监控.app`。

编译依赖：`clang`、`swiftc`（Xcode 命令行工具自带）。

## 文件说明

| 文件 | 作用 |
|---|---|
| `sensors.c` / `sensors.h` | 传感器采集层，纯 C，无依赖 |
| `main.swift` | 界面与交互，AppKit |
| `icongen.swift` | 图标生成器 |
| `build.sh` | 一键构建 |
| `硬件监控.app` | 成品 |
