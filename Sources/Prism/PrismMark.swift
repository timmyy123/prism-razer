import AppKit

/// Prism's own mark: a ring of colour segments around a dot.
/// Drawn in code as a template image, so it follows the menu bar's light/dark tint.
enum PrismMark {
    static let menuBar: NSImage = {
        let size = NSSize(width: 18, height: 18)
        let img = NSImage(size: size, flipped: false) { _ in
            NSColor.black.set()
            let c = NSPoint(x: 9, y: 9)
            // Six ring segments with gaps, plus a centre dot: same mark as the app icon.
            for i in 0..<6 {
                let start = 90 - CGFloat(i) * 60 - 7
                let arc = NSBezierPath()
                arc.appendArc(withCenter: c, radius: 6.25, startAngle: start, endAngle: start - 46, clockwise: true)
                arc.lineWidth = 2.5
                arc.stroke()
            }
            NSBezierPath(ovalIn: NSRect(x: 7.25, y: 7.25, width: 3.5, height: 3.5)).fill()
            return true
        }
        img.isTemplate = true
        return img
    }()
}
