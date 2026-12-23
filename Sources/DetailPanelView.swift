import AppKit

/// Scrollable detail panel shown when the menu bar item is clicked.
final class DetailPanelView: NSView {

    private let scrollView = NSScrollView()
    private let stack = NSStackView()

    // CPU section
    private let cpuHeader = SectionHeaderView()
    private let cpuOverallBar = UsageBarView()
    private let coreGrid = CoreGridView()
    private let cpuSpark = SparklineView()

    // Memory section
    private let memHeader = SectionHeaderView()
    private let memBar = UsageBarView()
    private let memDetailView = ProcessListView()

    // Load section
    private let loadHeader = SectionHeaderView()
    private let loadLabel = NSTextField(labelWithString: "")
    private let uptimeLabel = NSTextField(labelWithString: "")

    // Process section
    private let procHeader = SectionHeaderView()
    private let procToggle = NSSegmentedControl(labels: ["按 CPU", "按内存"],
                                                trackingMode: .selectOne,
                                                target: nil, action: nil)
    private let procList = ProcessListView()

    // Network / disk summary
    private let ioHeader = SectionHeaderView()
    private let ioLabel = NSTextField(labelWithString: "")

    var onProcessSortChanged: ((Int) -> Void)?

    private(set) var processSortIndex = 0

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setup()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setup()
    }

    /// Fixed content width so layout never depends on popover sizing timing.
    static let contentWidth: CGFloat = 430
    static let panelHeight: CGFloat = 520

    private func setup() {
        // Root view gets an explicit size; the popover keeps this fixed.
        frame = NSRect(x: 0, y: 0, width: Self.contentWidth, height: Self.panelHeight)

        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.hasVerticalScroller = true
        scrollView.drawsBackground = false
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        addSubview(scrollView)

        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.edgeInsets = NSEdgeInsets(top: 12, left: 16, bottom: 14, right: 16)
        stack.translatesAutoresizingMaskIntoConstraints = false

        // Use the stack directly as the scroll document view.
        scrollView.documentView = stack

        NSLayoutConstraint.activate([
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor),

            stack.leadingAnchor.constraint(equalTo: scrollView.contentView.leadingAnchor),
            stack.topAnchor.constraint(equalTo: scrollView.contentView.topAnchor),
            stack.widthAnchor.constraint(equalToConstant: Self.contentWidth)
        ])

        buildSections()
    }

    private func buildSections() {
        // --- CPU ---
        cpuHeader.title = "处理器"
        stack.addArrangedSubview(cpuHeader)
        width(cpuHeader)

        cpuOverallBar.label = "总占用"
        stack.addArrangedSubview(cpuOverallBar)
        width(cpuOverallBar)

        cpuSpark.lineColor = .systemBlue
        cpuSpark.filled = true
        stack.addArrangedSubview(cpuSpark)
        height(cpuSpark, 26)
        width(cpuSpark)

        let coreCaption = captionLabel("每核心占用")
        stack.addArrangedSubview(coreCaption)
        width(coreCaption)

        stack.addArrangedSubview(coreGrid)
        width(coreGrid)
        coreGrid.heightAnchor.constraint(greaterThanOrEqualToConstant: 26).isActive = true

        stack.addArrangedSubview(spacer(6))

        // --- Memory ---
        memHeader.title = "内存"
        stack.addArrangedSubview(memHeader)
        width(memHeader)

        memBar.label = "已用"
        stack.addArrangedSubview(memBar)
        width(memBar)

        memDetailView.accent = .systemPurple
        stack.addArrangedSubview(memDetailView)
        width(memDetailView)

        stack.addArrangedSubview(spacer(6))

        // --- Load / uptime ---
        loadHeader.title = "负载与运行"
        stack.addArrangedSubview(loadHeader)
        width(loadHeader)

        for label in [loadLabel, uptimeLabel] {
            label.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)
            label.textColor = .labelColor
            stack.addArrangedSubview(label)
            width(label)
        }

        stack.addArrangedSubview(spacer(6))

        // --- Processes ---
        let procHeaderRow = NSStackView()
        procHeaderRow.orientation = .horizontal
        procHeaderRow.alignment = .centerY
        procHeaderRow.distribution = .fill
        procHeader.title = "占用最高的进程"
        procHeaderRow.addArrangedSubview(procHeader)
        procHeaderRow.addArrangedSubview(NSView()) // flexible spacer
        procToggle.controlSize = .small
        procToggle.font = NSFont.systemFont(ofSize: 10)
        procToggle.selectedSegment = 0
        procToggle.target = self
        procToggle.action = #selector(sortChanged)
        procHeaderRow.addArrangedSubview(procToggle)
        stack.addArrangedSubview(procHeaderRow)
        width(procHeaderRow)
        procHeaderRow.heightAnchor.constraint(equalToConstant: 22).isActive = true

        stack.addArrangedSubview(procList)
        width(procList)

        stack.addArrangedSubview(spacer(6))

        // --- Network / disk ---
        ioHeader.title = "网络与磁盘"
        stack.addArrangedSubview(ioHeader)
        width(ioHeader)

        ioLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        ioLabel.textColor = .labelColor
        ioLabel.maximumNumberOfLines = 0
        stack.addArrangedSubview(ioLabel)
        width(ioLabel)
    }

    @objc private func sortChanged() {
        processSortIndex = procToggle.selectedSegment
        onProcessSortChanged?(processSortIndex)
    }

    // MARK: - Update

    struct Update {
        var cores: [Double]
        var overallCPU: Double
        var cpuTrend: [Double]
        var mem: MemBreakdown
        var net: NetSample
        var disk: DiskSample
        var diskIO: DiskIORate
        var load: (one: Double, five: Double, fifteen: Double)
        var uptime: TimeInterval
        var processes: [ProcInfo]
    }

    func apply(_ u: Update) {
        // CPU
        cpuOverallBar.fraction = u.overallCPU
        cpuOverallBar.valueText = Format.percent1(u.overallCPU)
        cpuOverallBar.barColor = colorForLoad(u.overallCPU)
        cpuSpark.values = u.cpuTrend
        coreGrid.cores = u.cores

        // Memory
        let mem = u.mem
        memBar.fraction = mem.usedPercent
        memBar.secondaryFraction = mem.total > 0 ? Double(mem.cached) / Double(mem.total) : nil
        memBar.valueText = Format.percent(mem.usedPercent)
        memBar.barColor = memColor(mem)
        memDetailView.rows = memoryRows(mem)

        // Load
        loadLabel.stringValue = String(format: "负载均值  1分钟 %.2f    5分钟 %.2f    15分钟 %.2f",
                                       u.load.one, u.load.five, u.load.fifteen)
        uptimeLabel.stringValue = "开机时长  \(Format.uptime(u.uptime))"

        // Processes
        procList.accent = .systemOrange
        procList.rows = u.processes.map { p in
            ProcessListView.Row(name: p.name, pid: p.pid,
                                cpuText: String(format: "%.1f%%", p.cpu),
                                memText: Format.bytesCompact(p.memBytes),
                                fraction: min(p.cpu / 100.0, 1))
        }

        // Network / disk
        var lines: [String] = []
        lines.append("↓ 下行 \(Format.rate(u.net.downBytesPerSec))    ↑ 上行 \(Format.rate(u.net.upBytesPerSec))")
        lines.append("磁盘读写  读 \(Format.rate(u.diskIO.readBytesPerSec))    写 \(Format.rate(u.diskIO.writeBytesPerSec))")
        if u.disk.total > 0 {
            lines.append("系统盘  已用 \(Format.bytes(u.disk.total - u.disk.free)) / \(Format.bytes(u.disk.total))  (\(Format.percent(u.disk.usedPercent)))")
        }
        ioLabel.stringValue = lines.joined(separator: "\n")
    }

    private func memoryRows(_ m: MemBreakdown) -> [ProcessListView.Row] {
        func row(_ name: String, _ bytes: UInt64, _ total: UInt64) -> ProcessListView.Row {
            let frac = total > 0 ? Double(bytes) / Double(total) : 0
            return ProcessListView.Row(name: name, pid: 0,
                                       cpuText: Format.percent(frac),
                                       memText: Format.bytes(bytes),
                                       fraction: frac)
        }
        var rows: [ProcessListView.Row] = []
        rows.append(row("App 内存", m.app, m.total))
        rows.append(row("联动内存 (Wired)", m.wired, m.total))
        rows.append(row("压缩内存", m.compressed, m.total))
        rows.append(row("缓存/可清除", m.cached, m.total))
        if m.swapTotal > 0 {
            rows.append(row("交换区使用", m.swapUsed, m.swapTotal))
        }
        return rows
    }

    // MARK: - Helpers

    private func colorForLoad(_ load: Double) -> NSColor {
        if load > 0.85 { return .systemRed }
        if load > 0.6 { return .systemOrange }
        return .systemBlue
    }

    private func memColor(_ m: MemBreakdown) -> NSColor {
        if m.usedPercent > 0.9 { return .systemRed }
        if m.usedPercent > 0.75 { return .systemOrange }
        return .systemPurple
    }

    private func captionLabel(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = NSFont.systemFont(ofSize: 10)
        label.textColor = .tertiaryLabelColor
        return label
    }

    private func spacer(_ height: CGFloat) -> NSView {
        let v = NSView()
        v.translatesAutoresizingMaskIntoConstraints = false
        v.heightAnchor.constraint(equalToConstant: height).isActive = true
        return v
    }

    private func width(_ view: NSView) {
        view.translatesAutoresizingMaskIntoConstraints = false
        let insets = stack.edgeInsets.left + stack.edgeInsets.right
        view.widthAnchor.constraint(equalToConstant: Self.contentWidth - insets).isActive = true
    }

    private func height(_ view: NSView, _ value: CGFloat) {
        view.translatesAutoresizingMaskIntoConstraints = false
        view.heightAnchor.constraint(equalToConstant: value).isActive = true
    }
}