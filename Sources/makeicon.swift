import AppKit

// Renders the app icon to a PNG at the requested pixel size.
// Usage: makeicon <output.png> <size>
let args = CommandLine.arguments
guard args.count >= 3, let px = Int(args[2]) else {
    FileHandle.standardError.write("usage: makeicon <out.png> <size>\n".data(using: .utf8)!)
    exit(1)
}
let outPath = args[1]

let size = CGFloat(px)
let image = NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
    let s = rect.width
    let tileInset = s * 0.06
    let tile = NSRect(x: tileInset, y: tileInset, width: s - tileInset * 2, height: s - tileInset * 2)
    let corner = tile.width * 0.2237
    let tilePath = NSBezierPath(roundedRect: tile, xRadius: corner, yRadius: corner)
    let gradient = NSGradient(colors: [
        NSColor(calibratedRed: 0.20, green: 0.24, blue: 0.34, alpha: 1),
        NSColor(calibratedRed: 0.09, green: 0.11, blue: 0.17, alpha: 1)
    ])
    gradient?.draw(in: tilePath, angle: -90)

    let center = NSPoint(x: s / 2, y: s * 0.44)
    let radius = s * 0.27
    let arc = NSBezierPath()
    arc.appendArc(withCenter: center, radius: radius, startAngle: 205, endAngle: -25, clockwise: false)
    arc.lineWidth = s * 0.062
    arc.lineCapStyle = .round
    NSColor(calibratedRed: 0.35, green: 0.85, blue: 0.62, alpha: 1).setStroke()
    arc.stroke()

    NSColor(white: 1, alpha: 0.28).setStroke()
    for i in 0...4 {
        let t = Double(i) / 4.0
        let angle = (205.0 - t * 230.0) * .pi / 180.0
        let inner = radius * 0.70
        let outer = radius * 0.86
        let tick = NSBezierPath()
        tick.move(to: NSPoint(x: center.x + cos(angle) * inner, y: center.y + sin(angle) * inner))
        tick.line(to: NSPoint(x: center.x + cos(angle) * outer, y: center.y + sin(angle) * outer))
        tick.lineWidth = s * 0.016
        tick.lineCapStyle = .round
        tick.stroke()
    }

    let needleAngle = CGFloat.pi / 5
    let needle = NSBezierPath()
    needle.move(to: center)
    needle.line(to: NSPoint(x: center.x + cos(needleAngle) * radius * 0.80,
                            y: center.y + sin(needleAngle) * radius * 0.80))
    needle.lineWidth = s * 0.045
    needle.lineCapStyle = .round
    NSColor.white.setStroke()
    needle.stroke()

    let hubR = s * 0.045
    let hub = NSBezierPath(ovalIn: NSRect(x: center.x - hubR, y: center.y - hubR,
                                          width: hubR * 2, height: hubR * 2))
    NSColor.white.setFill()
    hub.fill()
    return true
}

guard let tiff = image.tiffRepresentation,
      let rep = NSBitmapImageRep(data: tiff),
      let png = rep.representation(using: .png, properties: [:]) else {
    FileHandle.standardError.write("failed to render\n".data(using: .utf8)!)
    exit(1)
}
do {
    try png.write(to: URL(fileURLWithPath: outPath))
} catch {
    FileHandle.standardError.write("write failed: \(error)\n".data(using: .utf8)!)
    exit(1)
}