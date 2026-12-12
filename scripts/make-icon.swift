// Draws Mac Buddy's app icon and writes an .iconset folder. Run: swift scripts/make-icon.swift <out.iconset>
import AppKit

let out = URL(fileURLWithPath: CommandLine.arguments[1])
try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

func draw(_ px: Int) -> Data {
    let s = CGFloat(px)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let inset = s * 0.09
    let rect = NSRect(x: inset, y: inset, width: s - 2 * inset, height: s - 2 * inset)
    let shape = NSBezierPath(roundedRect: rect, xRadius: rect.width * 0.225, yRadius: rect.width * 0.225)
    NSGradient(colors: [NSColor(calibratedRed: 0.20, green: 0.78, blue: 0.62, alpha: 1),
                        NSColor(calibratedRed: 0.10, green: 0.42, blue: 0.80, alpha: 1)])!.draw(in: shape, angle: -70)
    // A friendly gauge: arc + needle + dot.
    let c = NSPoint(x: s / 2, y: s * 0.44)
    let r = rect.width * 0.30
    let arc = NSBezierPath()
    arc.appendArc(withCenter: c, radius: r, startAngle: 200, endAngle: -20, clockwise: true)
    arc.lineWidth = s * 0.06
    arc.lineCapStyle = .round
    NSColor.white.withAlphaComponent(0.95).setStroke()
    arc.stroke()
    let needle = NSBezierPath()
    needle.move(to: c)
    needle.line(to: NSPoint(x: c.x + r * 0.62 * cos(.pi * 0.30), y: c.y + r * 0.62 * sin(.pi * 0.30)))
    needle.lineWidth = s * 0.05
    needle.lineCapStyle = .round
    needle.stroke()
    NSColor.white.setFill()
    NSBezierPath(ovalIn: NSRect(x: c.x - s * 0.05, y: c.y - s * 0.05, width: s * 0.1, height: s * 0.1)).fill()
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

for base in [16, 32, 128, 256, 512] {
    try! draw(base).write(to: out.appendingPathComponent("icon_\(base)x\(base).png"))
    try! draw(base * 2).write(to: out.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
