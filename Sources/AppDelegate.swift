import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {

    private var statusItem: NSStatusItem!
    private var popover: NSPopover!
    private var detailView: DetailPanelView!
    private var timer: Timer?
    private var contextMenu: NSMenu?

    private let monitor = SystemMonitor()
    private let tracker = ProcessTracker()
    private let cpuTrend = TrendBuffer(capacity: 60)
    private let memTrend = TrendBuffer(capacity: 60)

    private let refreshInterval: TimeInterval = 1.5

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.image = IconFactory.menuBarIcon(size: 17)
            button.imagePosition = .imageLeading
            button.title = " …"
            button.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)
            button.target = self
            button.action = #selector(statusItemClicked)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.toolTip = "MacPulse — 左键查看详情，右键打开菜单"
        }

        buildMenu()

        setupPopover()

        // Warm up so the first delta-based reading is valid.
        _ = monitor.sampleCPU()
        _ = tracker.topByCPU(limit: 1)

        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: refreshInterval, repeats: true) { [weak self] _ in
            self?.refresh()
        }
        RunLoop.current.add(timer!, forMode: .common)
    }

    /// Right-click menu with an explicit Quit entry.
    private func buildMenu() {
        let menu = NSMenu()

        let about = NSMenuItem(title: "关于 MacPulse", action: #selector(showAbout), keyEquivalent: "")
        about.target = self
        menu.addItem(about)

        menu.addItem(.separator())

        let quit = NSMenuItem(title: "退出 MacPulse", action: #selector(quit), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)

        self.contextMenu = menu
    }

    private func setupPopover() {
        popover = NSPopover()
        popover.behavior = .transient
        popover.animates = false

        detailView = DetailPanelView()
        detailView.onProcessSortChanged = { [weak self] _ in
            self?.refresh()
        }

        let vc = NSViewController()
        vc.view = detailView
        popover.contentViewController = vc
        popover.contentSize = NSSize(width: DetailPanelView.contentWidth,
                                     height: DetailPanelView.panelHeight)
    }

    // MARK: - Refresh

    private func refresh() {
        let cpu = monitor.sampleCPU()
        let mem = monitor.sampleMemory()
        let net = monitor.sampleNet()
        let disk = monitor.sampleDisk()

        cpuTrend.append(cpu.overall)
        memTrend.append(mem.usedPercent)

        updateStatusItem(cpu: cpu.overall, mem: mem, net: net, disk: disk)

        // Process enumeration and IOKit disk-I/O scans are comparatively
        // expensive; only run them while the detail panel is visible.
        if popover.isShown {
            let diskIO = monitor.sampleDiskIO()
            let load = monitor.loadAverages()
            let uptime = monitor.uptime()
            let processes: [ProcInfo]
            if detailView.processSortIndex == 1 {
                processes = tracker.topByMemory(limit: 6)
            } else {
                processes = tracker.topByCPU(limit: 6)
            }
            let update = DetailPanelView.Update(
                cores: cpu.cores,
                overallCPU: cpu.overall,
                cpuTrend: cpuTrend.ordered,
                mem: mem,
                net: net,
                disk: disk,
                diskIO: diskIO,
                load: load,
                uptime: uptime,
                processes: processes
            )
            detailView.apply(update)
        }
    }

    private func updateStatusItem(cpu: Double, mem: MemBreakdown, net: NetSample, disk: DiskSample) {
        guard let button = statusItem.button else { return }
        let cpuText = Format.percent(cpu)
        let memText = Format.percent(mem.usedPercent)
        button.title = " \(cpuText)  \(memText)"
        button.toolTip = String(
            format: "CPU %@  ·  内存 %@ (%@/%@)\n网络 ↓%@  ↑%@  ·  磁盘 %@",
            cpuText,
            memText,
            Format.bytes(mem.total - mem.free),
            Format.bytes(mem.total),
            Format.rateCompact(net.downBytesPerSec),
            Format.rateCompact(net.upBytesPerSec),
            Format.percent(disk.usedPercent)
        )
    }

    // MARK: - Actions

    /// Routes left-click to the popover and right-click to the context menu.
    @objc private func statusItemClicked() {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp {
            popover.performClose(nil)
            if let menu = contextMenu, let button = statusItem.button {
                menu.popUp(positioning: nil,
                           at: NSPoint(x: 0, y: button.bounds.height + 4),
                           in: button)
            }
        } else {
            togglePopover()
        }
    }

    @objc private func showAbout() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "MacPulse"
        alert.informativeText = "macOS 菜单栏实时性能监控\n\nCPU / 内存 / 网络 / 磁盘\n左键点击图标查看详情，右键打开此菜单。"
        alert.alertStyle = .informational
        alert.addButton(withTitle: "好")
        alert.runModal()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    @objc private func togglePopover() {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            NSApp.activate(ignoringOtherApps: true)
            refresh()
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        timer?.invalidate()
    }
}