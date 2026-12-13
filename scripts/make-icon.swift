// Turns assets/yarrow-logo.png into an .iconset folder. Run: swift scripts/make-icon.swift <out.iconset>
import AppKit

let out = URL(fileURLWithPath: CommandLine.arguments[1])
try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
guard let logo = NSImage(contentsOfFile: "assets/yarrow-logo.png") else { fatalError("Run this from the repository's top folder") }

func draw(_ px: Int) -> Data {
    let s = CGFloat(px)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    // The logo is 26 pixels wide on a 32-pixel canvas, so every size from 32 up stays sharp. Its stepped
    // corners are filled out to Apple's icon shape; otherwise macOS puts a dark frame around it.
    let pixel = s / 32
    let tile = NSRect(x: 3 * pixel, y: 3 * pixel, width: 26 * pixel, height: 26 * pixel)
    NSBezierPath(roundedRect: tile, xRadius: tile.width * 0.225, yRadius: tile.width * 0.225).addClip()
    NSColor(deviceRed: 0x1F / 255, green: 0xC7 / 255, blue: 0x62 / 255, alpha: 1).set()
    tile.fill()
    NSColor(deviceRed: 0x17 / 255, green: 0xA0 / 255, blue: 0x4D / 255, alpha: 1).set()
    NSRect(x: tile.minX, y: tile.minY, width: tile.width, height: 5 * pixel).fill()
    NSColor(deviceRed: 0x4B / 255, green: 0xE0 / 255, blue: 0x88 / 255, alpha: 1).set()
    NSRect(x: tile.minX, y: tile.maxY - 5 * pixel, width: tile.width, height: 5 * pixel).fill()
    NSGraphicsContext.current?.imageInterpolation = px < 32 ? .high : .none
    logo.draw(in: tile)
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

for base in [16, 32, 128, 256, 512] {
    try! draw(base).write(to: out.appendingPathComponent("icon_\(base)x\(base).png"))
    try! draw(base * 2).write(to: out.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
