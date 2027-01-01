import Cocoa

// ---- C 传感器层 ----
@_silgen_name("sens_init")          func sens_init() -> Int32
@_silgen_name("sens_cpu_temp")      func sens_cpu_temp() -> Double
@_silgen_name("sens_cpu_load")      func sens_cpu_load() -> Double
@_silgen_name("sens_mem_used_gb")   func sens_mem_used_gb() -> Double
@_silgen_name("sens_mem_total_gb")  func sens_mem_total_gb() -> Double
@_silgen_name("sens_fan_count")     func sens_fan_count() -> Int32
@_silgen_name("sens_fan_rpm")       func sens_fan_rpm(_ i: Int32) -> Double
@_silgen_name("sens_gpu_util")      func sens_gpu_util() -> Int32
@_silgen_name("sens_gpu_mem_used_gb") func sens_gpu_mem_used_gb() -> Double
@_silgen_name("sens_power_w")        func sens_power_w() -> Double
@_silgen_name("sens_mem_top_refresh") func sens_mem_top_refresh(_ limit: Int32) -> Int32
@_silgen_name("sens_mem_top_name")    func sens_mem_top_name(_ i: Int32) -> UnsafePointer<CChar>?
@_silgen_name("sens_mem_top_gb")      func sens_mem_top_gb(_ i: Int32) -> Double
@_silgen_name("sens_mem_top_pid")     func sens_mem_top_pid(_ i: Int32) -> Int32
@_silgen_name("sens_mem_top_path")    func sens_mem_top_path(_ i: Int32) -> UnsafePointer<CChar>?
@_silgen_name("sens_net_rate")        func sens_net_rate(_ rx: UnsafeMutablePointer<Double>, _ tx: UnsafeMutablePointer<Double>) -> Int32
@_silgen_name("sens_cpu_top_refresh") func sens_cpu_top_refresh(_ limit: Int32) -> Int32
@_silgen_name("sens_cpu_top_reset")   func sens_cpu_top_reset()
@_silgen_name("sens_cpu_top_name")    func sens_cpu_top_name(_ i: Int32) -> UnsafePointer<CChar>?
@_silgen_name("sens_cpu_top_path")    func sens_cpu_top_path(_ i: Int32) -> UnsafePointer<CChar>?
@_silgen_name("sens_cpu_top_pct")     func sens_cpu_top_pct(_ i: Int32) -> Double
@_silgen_name("sens_cpu_top_pid")     func sens_cpu_top_pid(_ i: Int32) -> Int32

// 展开尺寸
let W: CGFloat = 288
let H: CGFloat = 350
// 收起尺寸（一条，不挡视线）
// 268 宽：从 212 加宽，放得下第 5 项「功耗」；仍是单行 44 高
let MW: CGFloat = 268
let MH: CGFloat = 44

let PAD: CGFloat = 16

// 面板底色不透明度：数值越低越透。真实模糊由底下的毛玻璃（.behindWindow）提供，
// 这层只是压住对比度保证文字可读。
var TINT_DARK: CGFloat = 0.40
var TINT_LIGHT: CGFloat = 0.42

/// 四档透明度，右键面板切换
enum Glass: Int, CaseIterable {
    case clearer = 0, airy = 1, standard = 2, solid = 3

    var title: String {
        switch self {
        case .clearer:  return "更透"
        case .airy:     return "通透"
        case .standard: return "标准"
        case .solid:    return "接近实心"
        }
    }
    var dark: CGFloat {
        switch self {
        case .clearer:  return 0.24
        case .airy:     return 0.40
        case .standard: return 0.58
        case .solid:    return 0.88
        }
    }
    var light: CGFloat {
        switch self {
        case .clearer:  return 0.26
        case .airy:     return 0.42
        case .standard: return 0.60
        case .solid:    return 0.92
        }
    }
    static func current() -> Glass {
        let v = UserDefaults.standard.object(forKey: "glass") as? Int ?? Glass.airy.rawValue
        return Glass(rawValue: v) ?? .airy
    }
    func apply() { TINT_DARK = dark; TINT_LIGHT = light }
}

struct Snap {
    var cpuTemp: Double = 0
    var cpuLoad: Double = 0
    var memUsed: Double = 0
    var memTotal: Double = 0
    var fanCount: Int = 0
    var fan0: Double = 0
    var fan1: Double = 0
    var gpuUtil: Int = -1
    var gpuMem: Double = 0
    var powerW: Double = -1
    var netDown: Double = -1   // B/s，-1=还没测到
    var netUp: Double = -1
}

enum PanelMode { case main, memTop, cpuTop }

final class PanelView: NSView {
    var s = Snap()
    var clock = ""
    var expanded = true
    var mode: PanelMode = .main
    /// 内存排行数据（从大到小），由 AppDelegate 每秒刷进
    var topProcs: [(name: String, gb: Double)] = []
    /// CPU 排行数据（%，每秒刷新）
    var topCpus: [(name: String, pct: Double)] = []
    var boxW: CGFloat = W
    var boxH: CGFloat = H
    var histGpu: [Double] = []
    var weatherText = ""          // 例如「香港 多云 9°」
    var onToggle: (() -> Void)?
    var onClose: (() -> Void)?
    var onOpenMemTop: (() -> Void)?
    var onCloseMemTop: (() -> Void)?
    var onOpenCpuTop: (() -> Void)?
    var onCloseCpuTop: (() -> Void)?
    var onDragBegin: (() -> Void)?
    var onDragEnd: (() -> Void)?

    /// 鼠标按下点相对窗口原点的偏移（屏幕坐标，固定不变）
    private var dragOffset: NSPoint?
    private var moved = false
    private var pressHandled = false
    private var dragging = false

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    // ---------- 文字 ----------
    func font(_ size: CGFloat, _ weight: NSFont.Weight) -> NSFont {
        NSFont.systemFont(ofSize: size, weight: weight)
    }
    func mono(_ size: CGFloat, _ weight: NSFont.Weight) -> NSFont {
        NSFont.monospacedDigitSystemFont(ofSize: size, weight: weight)
    }

    @discardableResult
    func txt(_ str: String, _ x: CGFloat, _ y: CGFloat, _ f: NSFont,
             _ color: NSColor, kern: CGFloat = 0) -> CGFloat {
        var attrs: [NSAttributedString.Key: Any] = [.font: f, .foregroundColor: color]
        if kern != 0 { attrs[.kern] = kern }
        let a = NSAttributedString(string: str, attributes: attrs)
        a.draw(at: NSPoint(x: x, y: y))
        return a.size().width
    }

    func measure(_ str: String, _ f: NSFont) -> CGFloat {
        NSAttributedString(string: str, attributes: [.font: f]).size().width
    }

    @discardableResult
    func txtR(_ str: String, _ right: CGFloat, _ y: CGFloat, _ f: NSFont, _ color: NSColor) -> CGFloat {
        let w = measure(str, f)
        txt(str, right - w, y, f, color)
        return w
    }

    var isDark: Bool {
        effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
    }

    func sep(_ y: CGFloat, inset: CGFloat = 0) {
        let p = NSBezierPath()
        p.move(to: NSPoint(x: inset, y: y + 0.5))
        p.line(to: NSPoint(x: boxW - inset, y: y + 0.5))
        p.lineWidth = 1
        NSColor(white: isDark ? 1.0 : 0.0, alpha: isDark ? 0.11 : 0.09).setStroke()
        p.stroke()
    }

    func bar(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ pct: CGFloat, _ color: NSColor) {
        let bg = NSBezierPath(roundedRect: NSRect(x: x, y: y, width: w, height: h),
                              xRadius: h / 2, yRadius: h / 2)
        NSColor.labelColor.withAlphaComponent(0.10).setFill()
        bg.fill()
        let p = max(0, min(1, pct))
        if p < 0.005 { return }
        let fg = NSBezierPath(roundedRect: NSRect(x: x, y: y, width: max(h, w * p), height: h),
                              xRadius: h / 2, yRadius: h / 2)
        color.setFill()
        fg.fill()
    }

    /// 分段条：按比例依次铺色，整体裁成圆角。用来表达「一块内存里各占多少」
    func stackedBar(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat,
                    _ segs: [(CGFloat, NSColor)]) {
        let bg = NSBezierPath(roundedRect: NSRect(x: x, y: y, width: w, height: h),
                              xRadius: h / 2, yRadius: h / 2)
        NSColor.labelColor.withAlphaComponent(0.10).setFill()
        bg.fill()
        guard let g = NSGraphicsContext.current else { return }
        g.saveGraphicsState()
        bg.addClip()
        var cx = x
        for (frac, color) in segs {
            let sw = w * max(0, min(1, frac))
            if sw <= 0.5 { continue }
            color.setFill()
            NSRect(x: cx, y: y, width: sw, height: h).fill()
            cx += sw
        }
        g.restoreGraphicsState()
    }

    func spark(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat,
               _ data: [Double], _ color: NSColor) {
        guard data.count > 1 else { return }
        let line = NSBezierPath()
        let fill = NSBezierPath()
        fill.move(to: NSPoint(x: x, y: y + h))
        for (i, v) in data.enumerated() {
            let px = x + w * CGFloat(i) / 59.0
            let py = y + h - h * CGFloat(min(1, max(0, v)))
            if i == 0 {
                line.move(to: NSPoint(x: px, y: py))
                fill.move(to: NSPoint(x: px, y: py))
            } else {
                line.line(to: NSPoint(x: px, y: py))
                fill.line(to: NSPoint(x: px, y: py))
            }
        }
        fill.line(to: NSPoint(x: x + w * CGFloat(data.count - 1) / 59.0, y: y + h))
        fill.close()
        color.withAlphaComponent(0.13).setFill()
        fill.fill()

        line.lineWidth = 1.5
        line.lineJoinStyle = .round
        color.setStroke()
        line.stroke()
    }

    func chevron(_ cx: CGFloat, _ cy: CGFloat, up: Bool, _ color: NSColor) {
        let p = NSBezierPath()
        let w: CGFloat = 4.5
        if up {
            p.move(to: NSPoint(x: cx - w, y: cy + 2.2))
            p.line(to: NSPoint(x: cx, y: cy - 2.2))
            p.line(to: NSPoint(x: cx + w, y: cy + 2.2))
        } else {
            p.move(to: NSPoint(x: cx - w, y: cy - 2.2))
            p.line(to: NSPoint(x: cx, y: cy + 2.2))
            p.line(to: NSPoint(x: cx + w, y: cy - 2.2))
        }
        p.lineWidth = 1.4
        p.lineCapStyle = .round
        p.lineJoinStyle = .round
        color.setStroke()
        p.stroke()
    }

    // ---------- 主绘制 ----------
    override func draw(_ dirty: NSRect) {
        let bg = isDark
            ? NSColor(srgbRed: 0.098, green: 0.102, blue: 0.113, alpha: TINT_DARK)
            : NSColor(srgbRed: 0.965, green: 0.969, blue: 0.976, alpha: TINT_LIGHT)
        let body = NSBezierPath(roundedRect: NSRect(x: 0, y: 0, width: boxW, height: boxH),
                                xRadius: 12, yRadius: 12)
        bg.setFill(); body.fill()

        if mode == .memTop { drawMemTop() }
        else if mode == .cpuTop { drawCpuTop() }
        else if expanded { drawFull() } else { drawMini() }
    }

    private func tempColor() -> NSColor {
        let t = s.cpuTemp
        return t >= 88 ? .systemRed : (t >= 72 ? .systemOrange : .labelColor)
    }

    // ---------- 收起态：一条 ----------
    private func drawMini() {
        let lbl = font(8.5, .medium)
        let val = mono(14, .semibold)
        let lblC = NSColor.tertiaryLabelColor
        let dimNum = NSColor.labelColor.withAlphaComponent(0.85)

        let gpu = s.gpuUtil >= 0 ? "\(s.gpuUtil)%" : "--"
        let pwr = s.powerW > 0 ? String(format: "%.1fW", s.powerW) : "--"
        let items: [(String, String, NSColor)] = [
            ("GPU", gpu, dimNum),
            ("温度", String(format: "%.0f°", s.cpuTemp), tempColor()),
            ("占用", "\(Int((s.cpuLoad * 100).rounded()))%", dimNum),
            ("内存", String(format: "%.1fG", s.memUsed), dimNum),
            ("功耗", pwr, dimNum),
        ]
        let xs: [CGFloat] = [11, 56, 101, 143, 193]
        for (i, it) in items.enumerated() {
            txt(it.0, xs[i], 5, lbl, lblC)
            txt(it.1, xs[i], 15, val, it.2)
        }

        // 右侧展开提示
        chevron(boxW - 12, 22, up: false, NSColor.tertiaryLabelColor)

    }

    // ---------- 展开态 ----------
    private func drawFull() {
        let cap = NSColor.labelColor.withAlphaComponent(0.78)     // 小标签
        let sub = NSColor.labelColor.withAlphaComponent(0.60)     // 次要说明 / 单位
        let numC = NSColor.labelColor
        let accent = NSColor.controlAccentColor

        // 标题行
        txt("硬件监控", PAD, 12, font(12.5, .semibold), numC, kern: 0.4)

        // 天气：标题与 ⌃ 之间右对齐；太长先去掉城市，再不行只留温度
        if !weatherText.isEmpty {
            let wf = font(10.5, .regular)
            let parts = weatherText.split(separator: " ")
            var ws = weatherText
            if measure(ws, wf) > 150, parts.count >= 3 { ws = parts.suffix(2).joined(separator: " ") }
            if measure(ws, wf) > 150, let last = parts.last { ws = String(last) }
            txtR(ws, W - PAD - 46, 14, wf, sub)
        }

        // 收起 ⌃
        chevron(W - PAD - 33, 20, up: true, NSColor.labelColor.withAlphaComponent(0.55))

        // 关闭 ×
        let cb = NSRect(x: W - PAD - 14, y: 13, width: 14, height: 14)
        let x1 = NSBezierPath()
        x1.move(to: NSPoint(x: cb.minX + 3.5, y: cb.minY + 3.5))
        x1.line(to: NSPoint(x: cb.maxX - 3.5, y: cb.maxY - 3.5))
        x1.move(to: NSPoint(x: cb.maxX - 3.5, y: cb.minY + 3.5))
        x1.line(to: NSPoint(x: cb.minX + 3.5, y: cb.maxY - 3.5))
        x1.lineWidth = 1.3
        NSColor.labelColor.withAlphaComponent(0.55).setStroke()
        x1.stroke()

        // ---- 主指标：GPU 占用 | 处理器温度（并列大数，无分隔线）----
        txt("图形处理器", PAD, 44, font(10.5, .medium), cap)
        txtR("处理器", W - PAD, 44, font(10.5, .medium), cap)

        let hero = mono(38, .semibold)
        let unit = font(15, .medium)
        drawParts([(s.gpuUtil >= 0 ? "\(s.gpuUtil)" : "--", hero, numC), ("%", unit, sub)],
                  x: PAD, y: 56)
        drawParts([(String(format: "%.0f", s.cpuTemp), hero, tempColor()), ("°C", unit, sub)],
                  rightX: W - PAD, y: 56)

        // GPU 60 秒走势
        spark(PAD, 110, W - PAD * 2, 24, histGpu, accent)

        // ---- CPU 占用 ----
        txt("占用", PAD, 146, font(10.5, .medium), cap)
        txtR("详情 ›", W - PAD, 146, font(10, .medium), NSColor.labelColor.withAlphaComponent(0.72))
        txtR("\(Int((s.cpuLoad * 100).rounded()))%", W - PAD - 36, 145, mono(12, .semibold), sub)
        bar(PAD, 164, W - PAD * 2, 4, CGFloat(s.cpuLoad), accent)

        // ---- 统一内存（整块可点：查看进程排行）----
        txt("统一内存", PAD, 182, font(10.5, .medium), cap)
        drawParts([(String(format: "%.1f", s.memUsed), mono(17, .semibold), numC),
                   (String(format: " / %.0f GB", s.memTotal), font(11, .medium), sub)],
                  rightX: W - PAD, y: 176)

        let gpuGB = max(0, min(s.gpuMem, s.memUsed))
        let otherGB = max(0, s.memUsed - gpuGB)
        let total = s.memTotal > 0 ? CGFloat(s.memTotal) : 64
        stackedBar(PAD, 206, W - PAD * 2, 6, [
            (CGFloat(gpuGB) / total, accent),
            (CGFloat(otherGB) / total, NSColor.labelColor.withAlphaComponent(0.34)),
        ])

        txt(String(format: "GPU %.1f GB · 其余 %.1f GB", gpuGB, otherGB), PAD, 218, font(10, .regular), sub)
        txtR("详情 ›", W - PAD, 218, font(10, .medium), NSColor.labelColor.withAlphaComponent(0.72))

        // ---- 风扇 / 整机功耗（两列）----
        txt("风扇", PAD, 246, font(10.5, .medium), cap)
        if s.fanCount >= 2 {
            drawParts([(String(format: "%.0f · %.0f", s.fan0, s.fan1), mono(13, .medium), numC),
                       (" RPM", font(10, .medium), sub)], x: PAD, y: 260)
        } else if s.fanCount == 1 {
            drawParts([(String(format: "%.0f", s.fan0), mono(13, .medium), numC),
                       (" RPM", font(10, .medium), sub)], x: PAD, y: 260)
        } else {
            drawParts([("--", mono(13, .medium), sub)], x: PAD, y: 260)
        }

        txtR("整机功耗", W - PAD, 246, font(10.5, .medium), cap)
        if s.powerW > 0 {
            drawParts([(String(format: "%.1f", s.powerW), mono(13, .medium), numC),
                       (" W", font(10, .medium), sub)], rightX: W - PAD, y: 260)
        } else {
            drawParts([("--", mono(13, .medium), sub)], rightX: W - PAD, y: 260)
        }

        // ---- 网络（下载 / 上传）----
        txt("网络", PAD, 286, font(10.5, .medium), cap)
        drawParts([("下载 ", font(10, .regular), sub), (rateStr(s.netDown), mono(12, .medium), numC),
                   ("   上传 ", font(10, .regular), sub), (rateStr(s.netUp), mono(12, .medium), numC)],
                  rightX: W - PAD, y: 284)

        // ---- 页脚 ----
        let dot = NSBezierPath(ovalIn: NSRect(x: PAD, y: H - 16, width: 5, height: 5))
        NSColor.systemRed.withAlphaComponent(0.85).setFill()
        dot.fill()
        txt("记录中 · 每 1 秒", PAD + 9, H - 20, font(10, .regular), sub)
        txtR(clock, W - PAD, H - 20, mono(10, .regular), sub)
    }

    /// 速率格式化（B/s → KB/s / MB/s / GB/s）
    private func rateStr(_ bps: Double) -> String {
        if bps < 0 { return "--" }
        if bps < 1024 { return String(format: "%.0f B/s", bps) }
        if bps < 1024 * 1024 { return String(format: "%.0f KB/s", bps / 1024) }
        if bps < 1024 * 1024 * 1024 { return String(format: "%.1f MB/s", bps / 1048576) }
        return String(format: "%.2f GB/s", bps / 1073741824)
    }

    /// 混排：大数字 + 小单位/说明，支持左对齐（x）或右对齐（rightX）
    private func drawParts(_ parts: [(String, NSFont, NSColor)],
                           x: CGFloat? = nil, rightX: CGFloat? = nil, y: CGFloat) {
        let att = NSMutableAttributedString()
        for (str, f, c) in parts {
            att.append(NSAttributedString(string: str, attributes: [.font: f, .foregroundColor: c]))
        }
        let w = att.size().width
        let px = rightX.map { $0 - w } ?? (x ?? 0)
        att.draw(at: NSPoint(x: px, y: y))
    }

    // ---------- 内存占用排行（点展开态的「统一内存」整块进入） ----------
    private func fitText(_ str: String, _ f: NSFont, _ maxW: CGFloat) -> String {
        if measure(str, f) <= maxW { return str }
        var s = str
        while s.count > 1 && measure(s + "…", f) > maxW { s.removeLast() }
        return s + "…"
    }

    private func drawRank(title: String, emptyText: String, hint: String,
                          rows: [(name: String, val: String, frac: Double)]) {
        let lblC = NSColor.secondaryLabelColor
        let numC = NSColor.labelColor
        let accent = NSColor.controlAccentColor

        txt(title, PAD, 13, font(13, .semibold), numC, kern: 0.5)
        txtR("返回", W - PAD - 24, 14, font(11, .medium), accent)

        // 关闭 ×
        let cb = NSRect(x: W - PAD - 14, y: 13, width: 14, height: 14)
        let x1 = NSBezierPath()
        x1.move(to: NSPoint(x: cb.minX + 3.5, y: cb.minY + 3.5))
        x1.line(to: NSPoint(x: cb.maxX - 3.5, y: cb.maxY - 3.5))
        x1.move(to: NSPoint(x: cb.maxX - 3.5, y: cb.minY + 3.5))
        x1.line(to: NSPoint(x: cb.minX + 3.5, y: cb.maxY - 3.5))
        x1.lineWidth = 1.3
        NSColor.secondaryLabelColor.setStroke()
        x1.stroke()

        sep(40)

        let n = min(rows.count, 8)
        if n == 0 {
            txt(emptyText, PAD, 70, font(11, .regular), lblC)
        }
        let nameF = font(11, .regular)
        let valF = mono(11, .medium)
        let valC = NSColor.labelColor.withAlphaComponent(0.88)
        var y: CGFloat = 50
        for i in 0..<n {
            let r = rows[i]
            let vw = measure(r.val, valF)
            txt(fitText(r.name, nameF, W - PAD * 2 - vw - 12), PAD, y, nameF, numC)
            txtR(r.val, W - PAD, y, valF, valC)
            // 条长相对榜首（第一名占满），差距一眼能看出来；绝对量看右边
            bar(PAD, y + 16, W - PAD * 2, 3, CGFloat(max(0, min(1, r.frac))), accent)
            y += 27
        }

        if n > 0 {
            txt(hint, PAD, 276, font(10, .regular), NSColor.tertiaryLabelColor)
        }

        // 页脚（与主面板一致）
        let dot = NSBezierPath(ovalIn: NSRect(x: PAD, y: H - 16, width: 5, height: 5))
        NSColor.systemRed.withAlphaComponent(0.85).setFill()
        dot.fill()
        txt("记录中 · 每 1 秒", PAD + 9, H - 20, font(10, .regular), NSColor.tertiaryLabelColor)
        txtR(clock, W - PAD, H - 20, mono(10, .regular), NSColor.tertiaryLabelColor)
    }

    private func drawMemTop() {
        let n = min(topProcs.count, 8)
        let mx = n > 0 ? max(0.001, topProcs[0].gb) : 1.0
        var rows: [(name: String, val: String, frac: Double)] = []
        for i in 0..<n {
            let p = topProcs[i]
            rows.append((name: p.name, val: String(format: "%.1f GB", p.gb), frac: p.gb / mx))
        }
        drawRank(title: "内存占用", emptyText: "读取进程内存…",
                 hint: "按物理内存占用排序 · 条长相对榜首 · 每秒刷新", rows: rows)
    }

    private func drawCpuTop() {
        let n = min(topCpus.count, 8)
        let mx = n > 0 ? max(0.001, topCpus[0].pct) : 1.0
        var rows: [(name: String, val: String, frac: Double)] = []
        for i in 0..<n {
            let p = topCpus[i]
            rows.append((name: p.name, val: String(format: "%.1f%%", p.pct), frac: p.pct / mx))
        }
        drawRank(title: "CPU 占用", emptyText: "采样进程 CPU 中…（约 1 秒）",
                 hint: "单核 100% 口径 · 条长相对榜首 · 每秒刷新", rows: rows)
    }

    // ---------- 交互 ----------    // ---------- 交互 ----------
    override func mouseDown(with e: NSEvent) {
        let p = convert(e.locationInWindow, from: nil)
        moved = false
        pressHandled = false
        dragging = false

        // 记录「鼠标点 - 窗口原点」的偏移，全程不变；之后每次按偏移反推原点，
        // 不能用 locationInWindow 的逐帧增量——窗口一动这个坐标就跟着变，会自己抵消掉位移
        if let win = window {
            let sp = win.convertPoint(toScreen: e.locationInWindow)
            dragOffset = NSPoint(x: sp.x - win.frame.origin.x, y: sp.y - win.frame.origin.y)
        } else {
            dragOffset = nil
        }

        // 关闭按钮按下即生效
        if expanded && p.y < 34 && p.x > boxW - PAD - 16 {
            pressHandled = true
            onClose?()
        }
    }

    override func mouseDragged(with e: NSEvent) {
        guard let off = dragOffset, let win = window else { return }
        // 用屏幕坐标算，避免窗口自身位移污染坐标
        let sp = win.convertPoint(toScreen: e.locationInWindow)

        if !moved {
            let dx = sp.x - (win.frame.origin.x + off.x)
            let dy = sp.y - (win.frame.origin.y + off.y)
            if abs(dx) < 2.0 && abs(dy) < 2.0 { return }
            moved = true
            dragging = true
            onDragBegin?()
        }
        win.setFrameOrigin(NSPoint(x: sp.x - off.x, y: sp.y - off.y))
    }

    override func mouseUp(with e: NSEvent) {
        let p = convert(e.locationInWindow, from: nil)
        dragOffset = nil
        if dragging {
            dragging = false
            onDragEnd?()
        }
        // 拖动过、或按下时已处理，都不再触发
        if moved || pressHandled { return }

        if mode == .memTop {
            // 内存排行视图：点任意处（× 已在按下时处理）回主面板
            onCloseMemTop?()
            return
        }
        if mode == .cpuTop {
            onCloseCpuTop?()
            return
        }

        if expanded {
            // 展开态：⌃ 收起；点「占用」区 → CPU 排行；点「统一内存」块 → 内存排行
            if p.y < 34 && p.x > boxW - PAD - 40 { onToggle?() }
            else if p.y > 138 && p.y < 172 { onOpenCpuTop?() }
            else if p.y > 174 && p.y < 240 { onOpenMemTop?() }
        } else {
            // 收起态：点任意位置展开
            onToggle?()
        }
    }
}

// MARK: - 数据记录
final class Recorder {
    private let dir: URL
    private var fh: FileHandle?
    private var curDay = ""
    private var sinceSync = 0
    private let dfDay: DateFormatter
    private let dfTs: DateFormatter

    init() {
        let base = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("硬件监控", isDirectory: true)
            .appendingPathComponent("数据", isDirectory: true)
        dir = base
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        dfDay = DateFormatter(); dfDay.dateFormat = "yyyy-MM-dd"
        dfTs = DateFormatter(); dfTs.dateFormat = "yyyy-MM-dd HH:mm:ss"
        cleanup(keepDays: 90)
    }

    private func cleanup(keepDays: Int) {
        guard let cutoff = Calendar.current.date(byAdding: .day, value: -keepDays, to: Date()) else { return }
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { return }
        for f in files where f.pathExtension == "csv" {
            let name = f.deletingPathExtension().lastPathComponent
            if let d = dfDay.date(from: name), d < cutoff {
                try? fm.removeItem(at: f)
            }
        }
    }

    /// 当天文件已存在但表头还是旧列（没有 power_w）时，只替换第一行
    private func ensurePowerHeader(_ url: URL, header: String) {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return }
        if text.hasPrefix("time,"), let nl = text.firstIndex(of: "\n") {
            if text[text.startIndex..<nl].contains("power_w") { return }
            let rest = text[text.index(after: nl)...]
            try? (header + rest).write(to: url, atomically: true, encoding: .utf8)
        }
    }

    func record(_ s: Snap, at now: Date) {
        let day = dfDay.string(from: now)
        if day != curDay {
            fh?.closeFile()
            fh = nil
            let url = dir.appendingPathComponent("\(day).csv")
            let header = "time,cpu_temp,cpu_load,mem_used_gb,gpu_util,gpu_mem_gb,fan1_rpm,fan2_rpm,power_w\n"
            // 注意：createFile 在文件已存在时会清空内容，只能用于「文件不存在」的分支
            if !FileManager.default.fileExists(atPath: url.path) {
                FileManager.default.createFile(atPath: url.path, contents: nil)
                fh = try? FileHandle(forWritingTo: url)
                fh?.write(header.data(using: .utf8)!)
            } else {
                let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
                let size = (attrs?[.size] as? NSNumber)?.intValue ?? 0
                if size == 0 {
                    fh = try? FileHandle(forWritingTo: url)
                    fh?.write(header.data(using: .utf8)!)
                } else {
                    // 当天文件是旧版本开的（表头没有 power_w）：只换第一行，历史行原样保留，
                    // 旧行用 DictReader 读时 power_w 自动为 None，不会丢数据
                    ensurePowerHeader(url, header: header)
                    fh = try? FileHandle(forWritingTo: url)
                    fh?.seekToEndOfFile()
                }
            }
            curDay = day
        }
        let gpu = s.gpuUtil >= 0 ? "\(s.gpuUtil)" : ""
        let pwr = s.powerW > 0 ? String(format: "%.1f", s.powerW) : ""
        let line = String(format: "%@,%.1f,%.1f,%.2f,%@,%.2f,%.0f,%.0f,%@\n",
                          dfTs.string(from: now), s.cpuTemp, s.cpuLoad * 100,
                          s.memUsed, gpu, s.gpuMem, s.fan0, s.fan1, pwr)
        fh?.write(line.data(using: .utf8)!)
        sinceSync += 1
        if sinceSync >= 60 {
            fh?.synchronizeFile()
            sinceSync = 0
        }
    }

    func close() {
        fh?.synchronizeFile()
        fh?.closeFile()
        fh = nil
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    var panel: NSPanel!
    var view: PanelView!
    var ve: NSVisualEffectView!
    var timer: Timer?
    var rec: Recorder?
    var expanded = true
    var memTopOn = false   // 内存排行视图是否显示中（决定 tick 要不要枚举进程）
    var cpuTopOn = false   // CPU 排行视图是否显示中
    var cpuTopReset = true
    let q = DispatchQueue(label: "sensor", qos: .utility)
    var weatherTimer: Timer?
    let wq = DispatchQueue(label: "weather", qos: .utility)

    /// 右键菜单：四档透明度
    lazy var glassMenu: NSMenu = {
        let m = NSMenu()
        m.delegate = self
        for g in Glass.allCases {
            let it = NSMenuItem(title: g.title, action: #selector(pickGlass(_:)),
                                keyEquivalent: "")
            it.tag = g.rawValue
            it.target = self
            m.addItem(it)
        }
        return m
    }()

    func menuNeedsUpdate(_ menu: NSMenu) {
        let cur = Glass.current().rawValue
        for it in menu.items { it.state = (it.tag == cur) ? .on : .off }
    }

    @objc func pickGlass(_ sender: NSMenuItem) {
        guard let g = Glass(rawValue: sender.tag) else { return }
        UserDefaults.standard.set(g.rawValue, forKey: "glass")
        g.apply()
        view.needsDisplay = true
    }

    func applicationDidFinishLaunching(_ n: Notification) {
        _ = sens_init()
        _ = sens_cpu_load()
        rec = Recorder()

        Glass.current().apply()
        expanded = UserDefaults.standard.object(forKey: "expanded") as? Bool ?? true

        let scr = NSScreen.main!.visibleFrame
        let startSize = expanded ? NSSize(width: W, height: H) : NSSize(width: MW, height: MH)

        panel = NSPanel(contentRect: NSRect(origin: .zero, size: startSize),
                        styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.isFloatingPanel = true
        panel.becomesKeyOnlyIfNeeded = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        ve = NSVisualEffectView(frame: NSRect(origin: .zero, size: startSize))
        ve.material = .hudWindow
        // 静止时用 .behindWindow：真实模糊背后的桌面，这是「苹果那层玻璃」的来源。
        // 拖动期间再切到 .withinWindow（见 onDragBegin），避免窗口快速移动时反复重采样留下残影
        ve.blendingMode = .behindWindow
        ve.state = .active
        ve.wantsLayer = true
        ve.layer?.cornerRadius = 12
        ve.layer?.masksToBounds = true
        ve.layer?.borderWidth = 1
        ve.layer?.borderColor = NSColor.white.withAlphaComponent(0.10).cgColor
        panel.contentView = ve

        view = PanelView(frame: NSRect(origin: .zero, size: startSize))
        view.expanded = expanded
        view.boxW = startSize.width
        view.boxH = startSize.height
        view.onToggle = { [weak self] in self?.toggle() }
        view.onClose = { NSApp.terminate(nil) }
        view.onOpenMemTop = { [weak self] in self?.enterMemTop() }
        view.onCloseMemTop = { [weak self] in self?.leaveMemTop() }
        view.onOpenCpuTop = { [weak self] in self?.enterCpuTop() }
        view.onCloseCpuTop = { [weak self] in self?.leaveCpuTop() }
        view.menu = glassMenu
        // 拖动开始：关阴影 + 停掉背景重采样，两者都是移动窗口时的开销大户
        view.onDragBegin = { [weak self] in
            guard let self = self else { return }
            self.panel.hasShadow = false
            self.ve.blendingMode = .withinWindow
        }
        view.onDragEnd = { [weak self] in
            guard let self = self else { return }
            self.ve.blendingMode = .behindWindow
            self.panel.hasShadow = true
        }
        ve.addSubview(view)

        var origin = NSPoint(x: scr.maxX - startSize.width - 20, y: scr.maxY - startSize.height - 20)
        let saved = UserDefaults.standard.string(forKey: "pos") ?? ""
        if saved.contains(",") {
            let p = saved.split(separator: ",").compactMap { Double($0) }
            if p.count == 2 {
                let cand = NSPoint(x: p[0], y: p[1])
                let f = NSRect(x: cand.x, y: cand.y, width: startSize.width, height: startSize.height)
                if scr.intersects(f) { origin = cand }
            }
        }
        // 小窗宽度变过（212 → 268），旧存档的 pos 可能让右边缘伸出屏幕，夹回可见区
        origin.x = max(scr.minX, min(origin.x, scr.maxX - startSize.width))
        origin.y = max(scr.minY, min(origin.y, scr.maxY - startSize.height))
        panel.setFrameOrigin(origin)
        panel.orderFrontRegardless()

        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.tick()
        }
        tick()
        startWeather()
    }

    // MARK: - 天气（联网）：按出口 IP 定位 + Open-Meteo 当前天气
    // 城市不准可用 defaults 覆盖：defaults write local.hwmon.mac weatherCity 深圳
    func startWeather() {
        if let cached = UserDefaults.standard.string(forKey: "weatherText"), !cached.isEmpty,
           let at = UserDefaults.standard.object(forKey: "weatherAt") as? Double,
           Date().timeIntervalSince1970 - at < 1800 {
            view.weatherText = cached
        }
        weatherRefresh()
        weatherTimer = Timer.scheduledTimer(withTimeInterval: 600, repeats: true) { [weak self] _ in
            self?.weatherRefresh()
        }
    }

    func weatherRefresh() {
        let override = (UserDefaults.standard.string(forKey: "weatherCity") ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        wq.async { [weak self] in
            guard let self = self, let text = AppDelegate.fetchWeather(override: override) else { return }
            DispatchQueue.main.async {
                UserDefaults.standard.set(text, forKey: "weatherText")
                UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "weatherAt")
                self.view.weatherText = text
                self.view.needsDisplay = true
            }
        }
    }

    static func httpJSON(_ url: URL, timeout: TimeInterval = 8) -> [String: Any]? {
        var req = URLRequest(url: url, timeoutInterval: timeout)
        req.cachePolicy = .reloadIgnoringLocalCacheData
        let sem = DispatchSemaphore(value: 0)
        var out: [String: Any]?
        URLSession.shared.dataTask(with: req) { data, _, _ in
            if let d = data, let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] { out = o }
            sem.signal()
        }.resume()
        _ = sem.wait(timeout: .now() + timeout + 1)
        return out
    }

    /// Open-Meteo 地理编码：中文库里城市叫「长春市」而不叫「长春」，直接搜会命中同名村子。
    /// 所以候选里优先取带人口（城市级）的，没有就补一个「市」字再搜。
    static func geocodeZh(_ name: String) -> (lat: Double, lon: Double, name: String)? {
        func search(_ q0: String) -> [[String: Any]] {
            let q = q0.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? q0
            guard let g = httpJSON(URL(string: "https://geocoding-api.open-meteo.com/v1/search?name=\(q)&count=10&language=zh&format=json")!),
                  let arr = g["results"] as? [[String: Any]] else { return [] }
            return arr
        }
        func pick(_ arr: [[String: Any]]) -> [String: Any]? {
            // 人口最大的那个（0/缺失表示村镇级）；全都没有人口数据则返回 nil
            var best: [String: Any]? = nil, bestPop = 0.0
            for c in arr {
                let p = (c["population"] as? NSNumber)?.doubleValue ?? 0
                if p > bestPop { bestPop = p; best = c }
            }
            return best
        }
        var f = pick(search(name))
        if f == nil && !name.hasSuffix("市") { f = pick(search(name + "市")) }
        guard let c = f,
              let la = (c["latitude"] as? NSNumber)?.doubleValue,
              let lo = (c["longitude"] as? NSNumber)?.doubleValue else { return nil }
        return (la, lo, (c["name"] as? String) ?? name)
    }

    static func fetchWeather(override: String) -> String? {
        var lat = 0.0, lon = 0.0, city = ""
        if !override.isEmpty {
            // 手动城市：Open-Meteo 地理编码（中文）
            guard let g = geocodeZh(override) else { return nil }
            lat = g.lat; lon = g.lon; city = g.name
        } else {
            // 自动：按出口 IP 定位（不需要权限）
            guard let g = httpJSON(URL(string: "https://ipwho.is/")!),
                  (g["success"] as? Bool) == true,
                  let la = (g["latitude"] as? NSNumber)?.doubleValue,
                  let lo = (g["longitude"] as? NSNumber)?.doubleValue else { return nil }
            lat = la; lon = lo
            let cc = (g["country_code"] as? String) ?? ""
            city = (g["city"] as? String) ?? (g["region"] as? String) ?? ""
            if cc == "HK" { city = "香港" } else if cc == "MO" { city = "澳门" }
        }
        let u = String(format: "https://api.open-meteo.com/v1/forecast?latitude=%.4f&longitude=%.4f&current=temperature_2m,weather_code&timezone=auto", lat, lon)
        guard let w = httpJSON(URL(string: u)!),
              let cur = w["current"] as? [String: Any],
              let t = (cur["temperature_2m"] as? NSNumber)?.doubleValue,
              let code = (cur["weather_code"] as? NSNumber)?.intValue else { return nil }
        let desc = wmoZh(code)
        let temp = Int(t.rounded())
        return city.isEmpty ? "\(desc) \(temp)°" : "\(city) \(desc) \(temp)°"
    }

    /// WMO 天气码 → 中文
    static func wmoZh(_ c: Int) -> String {
        switch c {
        case 0: return "晴"
        case 1: return "晴间少云"
        case 2: return "多云"
        case 3: return "阴"
        case 45, 48: return "雾"
        case 51, 53, 55: return "毛毛雨"
        case 56, 57: return "冻毛毛雨"
        case 61: return "小雨"
        case 63: return "中雨"
        case 65: return "大雨"
        case 66, 67: return "冻雨"
        case 71: return "小雪"
        case 73: return "中雪"
        case 75: return "大雪"
        case 77: return "雪粒"
        case 80: return "小阵雨"
        case 81: return "阵雨"
        case 82: return "强阵雨"
        case 85, 86: return "阵雪"
        case 95: return "雷阵雨"
        case 96, 99: return "雷暴冰雹"
        default: return "多云"
        }
    }

    /// 切换大/小，保持右上角不动
    func toggle() {
        expanded.toggle()
        UserDefaults.standard.set(expanded, forKey: "expanded")

        let sz = expanded ? NSSize(width: W, height: H) : NSSize(width: MW, height: MH)
        // 用「当前真实 frame」算锚点，绝不用动画中间态
        let cur = panel.frame
        let anchorX = cur.maxX, anchorY = cur.maxY
        let target = NSRect(x: anchorX - sz.width, y: anchorY - sz.height,
                            width: sz.width, height: sz.height)

        // 先同步切换视图状态与尺寸，再一次性设置窗口尺寸
        view.expanded = expanded
        view.boxW = sz.width
        view.boxH = sz.height
        view.frame = NSRect(origin: .zero, size: sz)
        ve.frame = NSRect(origin: .zero, size: sz)
        panel.setFrame(target, display: true)
        view.needsDisplay = true
        ve.needsDisplay = true
    }

    /// 进程名的中文显示：能拿到系统本地化名就用（微信 / 访达）；
    /// 否则按可执行路径找到所属 .app（Electron 主进程 → WorkBuddy），
    /// Helper 再按角色拼成「主 app 渲染进程 / GPU 进程 / 辅助进程」。认不出就保留原名。
    func zhProcessName(pid: Int32, raw: String, path: String) -> String {
        if let app = NSRunningApplication(processIdentifier: pid),
           let loc = app.localizedName, !loc.isEmpty {
            return loc
        }
        guard let r = path.range(of: ".app/") else { return raw }
        let appPath = String(path[..<r.lowerBound]) + ".app"
        var appName = (appPath as NSString).lastPathComponent
        if appName.hasSuffix(".app") { appName = String(appName.dropLast(4)) }
        if path.hasPrefix(appPath + "/Contents/MacOS/") { return appName }
        if raw.lowercased().contains("helper") {
            if raw.contains("Renderer") { return "\(appName) 渲染进程" }
            if raw.contains("GPU") { return "\(appName) GPU 进程" }
            if raw.contains("Plugin") { return "\(appName) 插件进程" }
            return "\(appName) 辅助进程"
        }
        return raw
    }

    func tick() {
        q.async { [weak self] in
            guard let self = self else { return }
            var s = Snap()
            s.cpuTemp = sens_cpu_temp()
            s.cpuLoad = sens_cpu_load()
            s.memUsed = sens_mem_used_gb()
            s.memTotal = sens_mem_total_gb()
            s.fanCount = Int(sens_fan_count())
            s.fan0 = sens_fan_rpm(0)
            s.fan1 = sens_fan_rpm(1)
            s.gpuUtil = Int(sens_gpu_util())
            s.gpuMem = sens_gpu_mem_used_gb()
            s.powerW = sens_power_w()
            var nrx = 0.0, ntx = 0.0
            if sens_net_rate(&nrx, &ntx) != 0 { s.netDown = nrx; s.netUp = ntx }

            // 只有内存排行视图开着才枚举进程（枚举 700 个 pid 是有代价的）
            var ctop: [(pid: Int32, raw: String, path: String, pct: Double)] = []
            if self.cpuTopOn {
                if self.cpuTopReset { sens_cpu_top_reset(); self.cpuTopReset = false }
                let n = Int(sens_cpu_top_refresh(8))
                for i in 0..<max(0, n) {
                    let nm = sens_cpu_top_name(Int32(i)).map { String(cString: $0) } ?? "?"
                    let pa = sens_cpu_top_path(Int32(i)).map { String(cString: $0) } ?? ""
                    ctop.append((sens_cpu_top_pid(Int32(i)), nm, pa, sens_cpu_top_pct(Int32(i))))
                }
            }
            var top: [(pid: Int32, raw: String, path: String, gb: Double)] = []
            if self.memTopOn {
                let c = Int(sens_mem_top_refresh(8))
                for i in 0..<max(0, c) {
                    let nm = sens_mem_top_name(Int32(i)).map { String(cString: $0) } ?? "?"
                    let pa = sens_mem_top_path(Int32(i)).map { String(cString: $0) } ?? ""
                    top.append((sens_mem_top_pid(Int32(i)), nm, pa, sens_mem_top_gb(Int32(i))))
                }
            }

            let now = Date()
            self.rec?.record(s, at: now)
            let df = DateFormatter()
            df.dateFormat = "HH:mm:ss"
            let c = df.string(from: now)

            DispatchQueue.main.async {
                self.view.s = s
                self.view.clock = c
                if self.memTopOn {
                    self.view.topProcs = top.map {
                        (self.zhProcessName(pid: $0.pid, raw: $0.raw, path: $0.path), $0.gb)
                    }
                }
                if self.cpuTopOn {
                    self.view.topCpus = ctop.map {
                        (self.zhProcessName(pid: $0.pid, raw: $0.raw, path: $0.path), $0.pct)
                    }
                }
                self.view.histGpu.append(max(0, Double(s.gpuUtil) / 100.0))
                if self.view.histGpu.count > 60 { self.view.histGpu.removeFirst() }
                self.view.needsDisplay = true
            }
        }
    }

    // MARK: - 内存排行视图的进出
    func enterMemTop() {
        memTopOn = true
        view.mode = .memTop
        tick()                       // 立刻抓一次，别让第一帧是空的
        view.needsDisplay = true
    }

    func leaveMemTop() {
        memTopOn = false
        view.mode = .main
        view.needsDisplay = true
    }

    func enterCpuTop() {
        cpuTopOn = true
        cpuTopReset = true
        view.mode = .cpuTop
        tick()                       // 立刻建基线；约 1 秒后出行
        view.needsDisplay = true
    }

    func leaveCpuTop() {
        cpuTopOn = false
        view.mode = .main
        view.needsDisplay = true
    }

    func applicationWillTerminate(_ n: Notification) {
        rec?.close()
        if let w = panel {
            UserDefaults.standard.set("\(w.frame.origin.x),\(w.frame.origin.y)", forKey: "pos")
        }
    }
}

let app = NSApplication.shared

// 单实例
let lockPath = NSHomeDirectory() + "/Library/Application Support/hwmon-mac.lock"
let lockFD = open(lockPath, O_CREAT | O_RDWR, 0o644)
if lockFD >= 0 && flock(lockFD, LOCK_EX | LOCK_NB) != 0 {
    exit(0)
}

let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
