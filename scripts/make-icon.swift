// Draws the app icon and writes Resources/AppIcon.icns. Run: swift scripts/make-icon.swift
import AppKit

func draw(_ px: Int) -> Data {
    let s = CGFloat(px)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    // macOS icon grid: 824/1024 body with rounded corners
    let inset = s * 100 / 1024, body = NSRect(x: inset, y: inset, width: s - 2 * inset, height: s - 2 * inset)
    let r = body.width * 0.225
    NSColor(calibratedRed: 0.09, green: 0.10, blue: 0.12, alpha: 1).setFill()
    NSBezierPath(roundedRect: body, xRadius: r, yRadius: r).fill()
    // three stacked "host" rows, the top one lit
    let rowW = body.width * 0.62, rowH = body.height * 0.13, x0 = body.midX - rowW / 2
    for i in 0..<3 {
        let y = body.minY + body.height * (0.24 + Double(i) * 0.19)
        let row = NSRect(x: x0, y: y, width: rowW, height: rowH)
        (i == 2 ? NSColor(calibratedRed: 0.23, green: 0.51, blue: 0.96, alpha: 1) : NSColor(white: 1, alpha: 0.13)).setFill()
        NSBezierPath(roundedRect: row, xRadius: rowH * 0.3, yRadius: rowH * 0.3).fill()
        NSColor(calibratedRed: 0.24, green: 0.86, blue: 0.52, alpha: i == 2 ? 1 : 0.55).setFill()
        let d = rowH * 0.34
        NSBezierPath(ovalIn: NSRect(x: row.minX + rowH * 0.4, y: row.midY - d / 2, width: d, height: d)).fill()
    }
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let fm = FileManager.default
let set = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("AppIcon.iconset")
try? fm.removeItem(at: set)
try! fm.createDirectory(at: set, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    try! draw(base).write(to: set.appendingPathComponent("icon_\(base)x\(base).png"))
    try! draw(base * 2).write(to: set.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", set.path, "-o", "Resources/AppIcon.icns"]
try! p.run(); p.waitUntilExit()
try! draw(1024).write(to: URL(fileURLWithPath: "Resources/AppIcon-1024.png"))
print(p.terminationStatus == 0 ? "wrote Resources/AppIcon.icns" : "iconutil failed")
