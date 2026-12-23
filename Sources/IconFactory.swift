import AppKit

/// Draws the menu bar glyph programmatically so no external asset is needed.
/// Rendered as a template image: macOS tints it for light/dark menu bars.
enum IconFactory {

    /// Menu bar icon: a speedometer-style dial with a needle.
    static func menuBarIcon(size: CGFloat = 18) -> NSImage {
        let image = NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            NSColor.black.setStroke()
            NSColor.black.setFill()

            let w = rect.width
            let h = rect.height

            // Dial body: rounded square frame.
            let inset = w * 0.06
            let frame = NSRect(x: inset, y: inset, width: w - inset * 2, height: h - inset * 2)
            let corner = frame.width * 0.28
            let framePath = NSBezierPath(roundedRect: frame, xRadius: corner, yRadius: corner)
            framePath.lineWidth = w * 0.085
            framePath.stroke()

            // Gauge arc inside the frame.
            let center = NSPoint(x: w / 2, y: h * 0.46)
            let radius = w * 0.28
            let arc = NSBezierPath()
            arc.appendArc(withCenter: center, radius: radius,
                          startAngle: 200, endAngle: -20, clockwise: false)
            arc.lineWidth = w * 0.075
            arc.lineCapStyle = .round
            arc.stroke()

            // Needle pointing up-right.
            let needle = NSBezierPath()
            let angle = CGFloat.pi / 5 // ~36 degrees above horizontal
            let tipX = center.x + cos(angle) * radius * 0.82
            let tipY = center.y + sin(angle) * radius * 0.82
            needle.move(to: center)
            needle.line(to: NSPoint(x: tipX, y: tipY))
            needle.lineWidth = w * 0.09
            needle.lineCapStyle = .round
            needle.stroke()

            // Hub dot.
            let hubR = w * 0.055
            let hub = NSBezierPath(ovalIn: NSRect(x: center.x - hubR, y: center.y - hubR,
                                                  width: hubR * 2, height: hubR * 2))
            hub.fill()

            return true
        }
        image.isTemplate = true
        return image
    }

    /// App icon for Finder / Dock: rounded-square badge with the gauge motif.
    static func appIcon(size: CGFloat = 512) -> NSImage {
        let image = NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            let s = rect.width

            // Rounded app tile background with vertical gradient.
            let tileInset = s * 0.06
            let tile = NSRect(x: tileInset, y: tileInset,
                              width: s - tileInset * 2, height: s - tileInset * 2)
            let corner = tile.width * 0.2237 // Apple squircle-ish radius
            let tilePath = NSBezierPath(roundedRect: tile, xRadius: corner, yRadius: corner)

            let gradient = NSGradient(colors: [
                NSColor(calibratedRed: 0.20, green: 0.24, blue: 0.34, alpha: 1),
                NSColor(calibratedRed: 0.09, green: 0.11, blue: 0.17, alpha: 1)
            ])
            gradient?.draw(in: tilePath, angle: -90)

            // Gauge arc (the accent).
            let center = NSPoint(x: s / 2, y: s * 0.44)
            let radius = s * 0.27
            let arc = NSBezierPath()
            arc.appendArc(withCenter: center, radius: radius,
                          startAngle: 205, endAngle: -25, clockwise: false)
            arc.lineWidth = s * 0.062
            arc.lineCapStyle = .round
            NSColor(calibratedRed: 0.35, green: 0.85, blue: 0.62, alpha: 1).setStroke()
            arc.stroke()

            // Faint tick marks along the arc.
            NSColor(white: 1, alpha: 0.28).setStroke()
            for i in 0...4 {
                let t = Double(i) / 4.0
                let angle = (205.0 - t * 230.0) * .pi / 180.0
                let inner = radius * 0.70
                let outer = radius * 0.86
                let tick = NSBezierPath()
                tick.move(to: NSPoint(x: center.x + cos(angle) * inner,
                                      y: center.y + sin(angle) * inner))
                tick.line(to: NSPoint(x: center.x + cos(angle) * outer,
                                      y: center.y + sin(angle) * outer))
                tick.lineWidth = s * 0.016
                tick.lineCapStyle = .round
                tick.stroke()
            }

            // Needle.
            let needleAngle = CGFloat.pi / 5
            let needle = NSBezierPath()
            needle.move(to: center)
            needle.line(to: NSPoint(x: center.x + cos(needleAngle) * radius * 0.80,
                                    y: center.y + sin(needleAngle) * radius * 0.80))
            needle.lineWidth = s * 0.045
            needle.lineCapStyle = .round
            NSColor.white.setStroke()
            needle.stroke()

            // Hub.
            let hubR = s * 0.045
            let hub = NSBezierPath(ovalIn: NSRect(x: center.x - hubR, y: center.y - hubR,
                                                  width: hubR * 2, height: hubR * 2))
            NSColor.white.setFill()
            hub.fill()

            return true
        }
        return image
    }
}