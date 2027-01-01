# DESIGN.md — 硬件监控 悬浮面板

> 从现有实现固化的设计事实（brownfield）。改 UI 先读这里。

## 表面（surfaces）
- **展开态** 288×350（`NSPanel` borderless + nonactivating，`NSVisualEffectView.hudWindow` + `.behindWindow` 毛玻璃，上叠 alpha 底色：暗 0.40 / 浅 0.42，右键四档）。
- **收起态** 268×44（5 项一行）。
- **内存排行** 288×350（同窗切换 `mode=.memTop`，点任意处返回）。
- **CPU 排行** 288×350（`mode=.cpuTop`，点任意处返回）。

## 网格与锚点（展开态，y 自顶向下）
- 边距 16；内容宽 256（x=16..272）。**无分隔线**。
- 标题行 12；标签 44；hero 数字 56（38pt）；走势 110..134；占用 146 / 条 164；
  统一内存 176..230（点开排行，命中区 y∈168..240）；两列 246/260；网络行 286/284；页脚 330..342。

## 字阶（系统苹方 + 等宽数字 SF）
- hero `mono(38,.semibold)` + 单位 `font(15,.medium)`；内存值 `mono(17,.semibold)`；
- 次要值 `mono(13,.medium)`；网络速率 `mono(12,.medium)`；标签 `font(10.5,.medium)`；说明 `font(10,.regular)`；页脚 `font(10,.regular)`；标题 `font(12.5,.semibold)` kern 0.4；天气 `font(10.5,.regular)`。

## 颜色角色
- 主文字 `labelColor`；标签 `labelColor@0.78`；说明/单位 `labelColor@0.60`；控件图标 `labelColor@0.55`；
- 强调 `controlAccentColor`：GPU 走势、占用条、内存款 GPU 段；
- 内存其余段 `labelColor@0.34`、底轨 `labelColor@0.10`；
- 温度语义：≥72°C orange、≥88°C red（默认主文字色）。

## 交互
- 标题右 ⌃ 收起；右上 × 退出；点「统一内存」整块 → 内存排行（详情 › 提示）；点「占用」区（y 138..172）→ CPU 排行；排行内点任意处返回。
- 网络行：`网络  下载 x 上传 y`（en* 物理网卡字节差分；单位自动 B/KB/MB/GB /**s**）。
- 拖动任意处（屏幕坐标锚定，1:1）；位置记忆 `pos`；`expanded`/`glass`/`weatherCity` 存 UserDefaults。
