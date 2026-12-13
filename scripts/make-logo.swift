// The Yarrow cat, drawn as a 26 x 26 pixel grid. Edit the rows, then run: swift scripts/make-logo.swift
// Each row is the left half; the right half mirrors it, except for the glints and the background.
import AppKit

let rows = [
    "....GGGGGGGGG",
    "..GGGGGGGGGGG",
    ".GGGGGGGGGGGG",
    ".GGCGGGGGGGGG",
    "GGGCCGGGGGGGG",
    "GGGCCCGGGGGGG",
    "GGGCPCCGGGGGG",
    "GGGCPPCCCCLCL",
    "GGGCPPCCCCLCL",
    "GGGCCCCCCCYYY",
    "GGGCCCCCCYYYK",
    "GGGCCCCCYYYYK",
    "GGGCCCCCYYYKK",
    "GGGCCCCCYYYKK",
    "GGGCCCCCYYYKK",
    "GGGCCCCCOYYYK",
    "GGGCCCCCCOOYK",
    "GCCCCCCCCCOOO",
    "GGGCCCCCCCCCC",
    "GCCCCCCCCCCCP",
    "GGGGCCCCCCCCM",
    "GGGGGCCCCCMMC",
    ".GGGGGGCCCCCC",
    ".GGGGGGGGGGGG",
    "..DDDDDDDDDDD",
    "....DDDDDDDDD",
]
let colours: [Character: Int] = [
    "A": 0x4BE088, "G": 0x1FC762, "D": 0x17A04D,   // tile: light top, middle, shaded bottom
    "C": 0x23252F, "L": 0x454957, "M": 0x8A8FA3,   // fur, stripes, mouth
    "P": 0xF08CA0, "Y": 0xFFC93C, "O": 0xF09A1F,   // ears and nose, eye, eye shade
    "K": 0x14151B, "W": 0xFFFFFF,                  // pupil, glint
]
var grid = rows.map { Array($0) + Array($0.reversed()) }
// The green fades from light to dark in checkered rows. With one flat green, macOS's dark icon style
// takes it for an empty background and turns it black.
for y in grid.indices { for x in grid[y].indices where grid[y][x] == "G" {
    let checker = (x + y) % 2 == 0
    if y < 3 || (y < 8 && checker) { grid[y][x] = "A" } else if y > 20 || (y > 14 && checker) { grid[y][x] = "D" }
} }
grid[11][9] = "W"; grid[11][10] = "W"; grid[12][9] = "W"

let cell = 40, side = grid.count
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side * cell, pixelsHigh: side * cell, bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
for (y, row) in grid.enumerated() {
    precondition(row.count == side, "Row \(y) has \(row.count) pixels")
    for (x, key) in row.enumerated() where key != "." {
        let c = colours[key]!
        NSColor(deviceRed: CGFloat(c >> 16 & 255) / 255, green: CGFloat(c >> 8 & 255) / 255, blue: CGFloat(c & 255) / 255, alpha: 1).set()
        NSRect(x: x * cell, y: (side - 1 - y) * cell, width: cell, height: cell).fill()
    }
}
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "assets/yarrow-logo.png"))
