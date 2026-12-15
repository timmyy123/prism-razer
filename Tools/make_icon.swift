// Renders Prism's app icon (segmented colour ring on a dark tile) to an .iconset, then build.sh turns it into AppIcon.icns.
// usage: swift Tools/make_icon.swift <out.iconset>
import AppKit

let out = URL(fileURLWithPath: CommandLine.arguments[1])
try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

func render(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = CGFloat(px) / 1024
    let ctx = NSGraphicsContext.current!.cgContext
    ctx.scaleBy(x: s, y: s)

    // Tile on Apple's 1024 grid (824 body, 100 margin).
    let tile = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 185, yRadius: 185)
    NSGradient(starting: NSColor(white: 0.17, alpha: 1), ending: NSColor(white: 0.06, alpha: 1))!.draw(in: tile, angle: -90)

    // Ring of six colour segments with small gaps: Prism's mark.
    let center = NSPoint(x: 512, y: 512)
    let colors: [NSColor] = [.systemRed, .systemOrange, .systemYellow, .systemGreen, .systemBlue, .systemPurple]
    let gap: CGFloat = 7 // degrees
    for (i, c) in colors.enumerated() {
        let start = 90 - CGFloat(i) * 60 - gap / 2
        let arc = NSBezierPath()
        arc.appendArc(withCenter: center, radius: 250, startAngle: start, endAngle: start - 60 + gap, clockwise: true)
        arc.lineWidth = 96
        arc.lineCapStyle = .butt
        c.setStroke()
        arc.stroke()
    }
    // Inner dot.
    NSColor(white: 1, alpha: 0.92).setFill()
    NSBezierPath(ovalIn: NSRect(x: 512 - 70, y: 512 - 70, width: 140, height: 140)).fill()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

for base in [16, 32, 128, 256, 512] {
    try render(base).write(to: out.appendingPathComponent("icon_\(base)x\(base).png"))
    try render(base * 2).write(to: out.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
