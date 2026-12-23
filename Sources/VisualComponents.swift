import AppKit

/// Lightweight line chart drawn with NSBezierPath, no external deps.
final class SparklineView: NSView {
    var values: [Double] = [] {          // expected 0...1
        didSet { needsDisplay = true }
    }
    var lineColor: NSColor = .controlAccentColor {
        didSet { needsDisplay = true }
    }
    var filled: Bool = true

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        guard values.count > 1 else { return }
        let inset: CGFloat = 2
        let rect = bounds.insetBy(dx: inset, dy: inset)
        guard rect.width > 0, rect.height > 0 else { return }

        let maxV = max(values.max() ?? 1, 0.0001)
        let stepX = rect.width / CGFloat(values.count - 1)

        let path = NSBezierPath()
        path.lineWidth = 1.5
        path.lineJoinStyle = .round
        path.lineCapStyle = .round

        for (i, v) in values.enumerated() {
            let x = rect.minX + CGFloat(i) * stepX
            let norm = CGFloat(min(max(v / maxV, 0), 1))
            let y = rect.maxY - norm * rect.height
            if i == 0 {
                path.move(to: NSPoint(x: x, y: y))
            } else {
                path.line(to: NSPoint(x: x, y: y))
            }
        }

        if filled {
            let fillPath = path.copy() as! NSBezierPath
            fillPath.line(to: NSPoint(x: rect.maxX, y: rect.maxY))
            fillPath.line(to: NSPoint(x: rect.minX, y: rect.maxY))
            fillPath.close()
            lineColor.withAlphaComponent(0.14).setFill()
            fillPath.fill()
        }

        lineColor.setStroke()
        path.stroke()
    }
}

/// Horizontal usage bar with a label and trailing value text.
final class UsageBarView: NSView {
    var label: String = "" { didSet { needsDisplay = true } }
    var valueText: String = "" { didSet { needsDisplay = true } }
    var fraction: Double = 0 { didSet { needsDisplay = true } }
    var barColor: NSColor = .controlAccentColor { didSet { needsDisplay = true } }
    var secondaryFraction: Double? = nil { didSet { needsDisplay = true } } // e.g. cached portion

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let labelWidth: CGFloat = 132
        let valueWidth: CGFloat = 76
        let barHeight: CGFloat = 7
        let font = NSFont.systemFont(ofSize: 11)

        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: NSColor.labelColor
        ]
        let valueAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular),
            .foregroundColor: NSColor.secondaryLabelColor
        ]

        let labelStr = NSAttributedString(string: label, attributes: attrs)
        labelStr.draw(at: NSPoint(x: 0, y: (bounds.height - font.pointSize) / 2 - 1))

        let valueStr = NSAttributedString(string: valueText, attributes: valueAttrs)
        let vsize = valueStr.size()
        valueStr.draw(at: NSPoint(x: bounds.width - vsize.width,
                                  y: (bounds.height - font.pointSize) / 2 - 1))

        let barX = labelWidth
        let barWidth = bounds.width - labelWidth - valueWidth
        guard barWidth > 10 else { return }
        let barY = (bounds.height - barHeight) / 2
        let trackRect = NSRect(x: barX, y: barY, width: barWidth, height: barHeight)

        let track = NSBezierPath(roundedRect: trackRect, xRadius: barHeight / 2, yRadius: barHeight / 2)
        NSColor.quaternaryLabelColor.setFill()
        track.fill()

        let frac = min(max(fraction, 0), 1)
        let fillWidth = max(barWidth * CGFloat(frac), frac > 0 ? barHeight : 0)
        if fillWidth > 0 {
            let fillRect = NSRect(x: barX, y: barY, width: fillWidth, height: barHeight)
            let fill = NSBezierPath(roundedRect: fillRect, xRadius: barHeight / 2, yRadius: barHeight / 2)
            barColor.setFill()
            fill.fill()
        }

        // Secondary segment (cached memory) drawn with a lighter tint on top.
        if let sec = secondaryFraction {
            let secFrac = min(max(sec, 0), 1)
            let secWidth = barWidth * CGFloat(secFrac)
            if secWidth > 1 {
                let secRect = NSRect(x: barX, y: barY, width: secWidth, height: barHeight)
                let secPath = NSBezierPath(roundedRect: secRect, xRadius: barHeight / 2, yRadius: barHeight / 2)
                NSColor.tertiaryLabelColor.setFill()
                secPath.fill()
            }
        }
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: 16)
    }
}

/// Per-core CPU usage grid.
final class CoreGridView: NSView {
    var cores: [Double] = [] { didSet { needsDisplay = true } }

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        guard !cores.isEmpty else { return }
        let columns = min(cores.count, 8)
        let rows = Int(ceil(Double(cores.count) / Double(columns)))
        let gap: CGFloat = 3
        let cellW = (bounds.width - gap * CGFloat(columns - 1)) / CGFloat(columns)
        let cellH = (bounds.height - gap * CGFloat(rows - 1)) / CGFloat(max(rows, 1))
        let font = NSFont.monospacedDigitSystemFont(ofSize: 8, weight: .medium)

        for (i, load) in cores.enumerated() {
            let col = i % columns
            let row = i / columns
            let x = CGFloat(col) * (cellW + gap)
            let y = CGFloat(row) * (cellH + gap)
            let cell = NSRect(x: x, y: y, width: cellW, height: cellH)

            // Background track.
            let track = NSBezierPath(roundedRect: cell, xRadius: 3, yRadius: 3)
            NSColor.quaternaryLabelColor.setFill()
            track.fill()

            // Fill grows from bottom.
            let frac = min(max(load, 0), 1)
            let fillH = max(cell.height * CGFloat(frac), frac > 0.01 ? 2 : 0)
            if fillH > 0 {
                let fillRect = NSRect(x: cell.minX, y: cell.maxY - fillH,
                                      width: cell.width, height: fillH)
                let fill = NSBezierPath(roundedRect: fillRect, xRadius: 3, yRadius: 3)
                color(for: load).withAlphaComponent(0.85).setFill()
                fill.fill()
            }

            // Percentage label centered.
            let pct = Int((load * 100).rounded())
            let text = "\(pct)"
            let attrs: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: load > 0.55 ? NSColor.white : NSColor.secondaryLabelColor
            ]
            let str = NSAttributedString(string: text, attributes: attrs)
            let size = str.size()
            str.draw(at: NSPoint(x: cell.midX - size.width / 2,
                                 y: cell.midY - size.height / 2))
        }
    }

    private func color(for load: Double) -> NSColor {
        if load > 0.85 { return .systemRed }
        if load > 0.6 { return .systemOrange }
        return .systemGreen
    }

    override var intrinsicContentSize: NSSize {
        let columns = min(max(cores.count, 1), 8)
        let rows = Int(ceil(Double(max(cores.count, 1)) / Double(columns)))
        return NSSize(width: NSView.noIntrinsicMetric,
                      height: CGFloat(rows) * 26)
    }
}

/// Two-column process list rendered as a simple table-like view.
final class ProcessListView: NSView {
    struct Row {
        var name: String
        var pid: Int32
        var cpuText: String
        var memText: String
        var fraction: Double
    }
    var rows: [Row] = [] { didSet { invalidateIntrinsicContentSize(); needsDisplay = true } }
    var accent: NSColor = .controlAccentColor

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let nameFont = NSFont.systemFont(ofSize: 11)
        let valueFont = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        let rowH: CGFloat = 18
        let cpuWidth: CGFloat = 58
        let memWidth: CGFloat = 66

        for (i, row) in rows.enumerated() {
            let y = CGFloat(i) * rowH
            let rowRect = NSRect(x: 0, y: y, width: bounds.width, height: rowH)

            if i % 2 == 1 {
                NSColor.quaternaryLabelColor.withAlphaComponent(0.35).setFill()
                rowRect.fill()
            }

            let nameW = bounds.width - cpuWidth - memWidth - 8
            let nameAttrs: [NSAttributedString.Key: Any] = [
                .font: nameFont,
                .foregroundColor: NSColor.labelColor
            ]
            let nameStr = NSAttributedString(string: row.name, attributes: nameAttrs)
            let textY = y + (rowH - nameFont.pointSize) / 2 - 1
            nameStr.draw(with: NSRect(x: 2, y: textY, width: nameW, height: rowH),
                         options: [.truncatesLastVisibleLine, .usesLineFragmentOrigin])

            let cpuAttrs: [NSAttributedString.Key: Any] = [
                .font: valueFont,
                .foregroundColor: NSColor.labelColor
            ]
            let cpuStr = NSAttributedString(string: row.cpuText, attributes: cpuAttrs)
            let cpuSize = cpuStr.size()
            cpuStr.draw(at: NSPoint(x: bounds.width - cpuWidth - memWidth + (cpuWidth - cpuSize.width) / 2,
                                    y: textY))

            let memAttrs: [NSAttributedString.Key: Any] = [
                .font: valueFont,
                .foregroundColor: NSColor.secondaryLabelColor
            ]
            let memStr = NSAttributedString(string: row.memText, attributes: memAttrs)
            let memSize = memStr.size()
            memStr.draw(at: NSPoint(x: bounds.width - memWidth + (memWidth - memSize.width) / 2,
                                    y: textY))
        }
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: CGFloat(rows.count) * 18)
    }
}

/// Small header strip for section titles inside the popover.
final class SectionHeaderView: NSView {
    var title: String = "" { didSet { needsDisplay = true } }
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11, weight: .semibold),
            .foregroundColor: NSColor.secondaryLabelColor
        ]
        NSAttributedString(string: title, attributes: attrs)
            .draw(at: NSPoint(x: 0, y: (bounds.height - 13) / 2))
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: 18)
    }
}