import Cocoa

// 用法: ./icongen <像素尺寸> <输出png路径>
let args = CommandLine.arguments
guard args.count >= 3, let size = Double(args[1]) else { exit(1) }
let out = args[2]
let S = CGFloat(size)

let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(S), pixelsHigh: Int(S),
                           bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
let ctx = NSGraphicsContext(bitmapImageRep: rep)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = ctx

// 底板
let inset = S * 0.045
let rect = CGRect(x: inset, y: inset, width: S - inset * 2, height: S - inset * 2)
let body = NSBezierPath(roundedRect: rect, xRadius: S * 0.225, yRadius: S * 0.225)
NSColor(srgbRed: 0.082, green: 0.086, blue: 0.098, alpha: 1).setFill()
body.fill()

// 三根橙色柱，递增
let bars: [(CGFloat, CGFloat)] = [(0.255, 0.30), (0.445, 0.46), (0.635, 0.62)]
for (bx, bh) in bars {
    let w = S * 0.11
    let h = S * bh
    let r = CGRect(x: S * bx, y: S * 0.195, width: w, height: h)
    let bp = NSBezierPath(roundedRect: r, xRadius: w * 0.34, yRadius: w * 0.34)
    NSColor(srgbRed: 1.0, green: 0.42, blue: 0.208, alpha: 1).setFill()
    bp.fill()
}

ctx.flushGraphics()
NSGraphicsContext.restoreGraphicsState()

let png = rep.representation(using: .png, properties: [:])!
try! png.write(to: URL(fileURLWithPath: out))
