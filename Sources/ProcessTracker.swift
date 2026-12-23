import Foundation
import Darwin

/// Tracks per-process CPU time between polls to derive instantaneous CPU percentage.
final class ProcessTracker {

    private struct Snapshot {
        var cpuNanos: Double
        var memBytes: UInt64
        var name: String
        var time: Date
    }

    private var previous: [Int32: Snapshot] = [:]
    private let coreCount: Double

    init() {
        coreCount = Double(ProcessInfo.processInfo.processorCount)
    }

    /// Returns processes sorted by CPU usage in percent (100 == one full core).
    func topByCPU(limit: Int) -> [ProcInfo] {
        let now = Date()
        var result: [ProcInfo] = []

        for raw in rawProcessList() {
            let pid = raw.pid
            var cpuPercent = 0.0
            if let prev = previous[pid] {
                let dt = now.timeIntervalSince(prev.time)
                if dt > 0.05 {
                    let deltaNanos = raw.cpuNanos - prev.cpuNanos
                    // cpu time / wall time * 100 -> percent of one core
                    cpuPercent = (deltaNanos / (dt * 1_000_000_000.0)) * 100.0
                }
            }
            previous[pid] = Snapshot(cpuNanos: raw.cpuNanos, memBytes: raw.memBytes,
                                     name: raw.name, time: now)

            // Drop dead pids lazily.
            result.append(ProcInfo(pid: pid, name: raw.name,
                                   cpu: max(cpuPercent, 0), memBytes: raw.memBytes))
        }

        // Prune snapshots for exited processes to avoid unbounded growth.
        if previous.count > 600 {
            let livePids = Set(result.map { $0.pid })
            previous = previous.filter { livePids.contains($0.key) }
        }

        return Array(result.sorted { $0.cpu > $1.cpu }.prefix(limit))
    }

    /// Returns processes sorted by resident memory bytes.
    func topByMemory(limit: Int) -> [ProcInfo] {
        let now = Date()
        var result: [ProcInfo] = []
        for raw in rawProcessList() {
            var cpuPercent = 0.0
            if let prev = previous[raw.pid] {
                let dt = now.timeIntervalSince(prev.time)
                if dt > 0.05 {
                    cpuPercent = ((raw.cpuNanos - prev.cpuNanos) / (dt * 1_000_000_000.0)) * 100.0
                }
            }
            previous[raw.pid] = Snapshot(cpuNanos: raw.cpuNanos, memBytes: raw.memBytes,
                                         name: raw.name, time: now)
            result.append(ProcInfo(pid: raw.pid, name: raw.name,
                                   cpu: max(cpuPercent, 0), memBytes: raw.memBytes))
        }
        return Array(result.sorted { $0.memBytes > $1.memBytes }.prefix(limit))
    }

    private struct RawProc {
        var pid: Int32
        var name: String
        var cpuNanos: Double
        var memBytes: UInt64
    }

    private func rawProcessList() -> [RawProc] {
        let pidCount = proc_listallpids(nil, 0)
        guard pidCount > 0 else { return [] }
        var pids = [pid_t](repeating: 0, count: Int(pidCount))
        let actual = proc_listallpids(&pids, Int32(Int(pidCount) * MemoryLayout<pid_t>.size))
        guard actual > 0 else { return [] }

        var out: [RawProc] = []
        let bufferSize = 4096
        let nameBuffer = UnsafeMutablePointer<CChar>.allocate(capacity: bufferSize)
        defer { nameBuffer.deallocate() }

        for i in 0..<Int(actual) {
            let pid = pids[i]
            if pid <= 0 { continue }
            var taskInfo = proc_taskinfo()
            let size = Int32(MemoryLayout<proc_taskinfo>.size)
            let rc = proc_pidinfo(pid, PROC_PIDTASKINFO, 0, &taskInfo, size)
            if rc != size { continue }

            memset(nameBuffer, 0, bufferSize)
            let nameLen = proc_name(pid, nameBuffer, UInt32(bufferSize))
            var name = nameLen > 0 ? String(cString: nameBuffer) : ""
            if name.isEmpty { name = "pid \(pid)" }

            let cpuNanos = Double(taskInfo.pti_total_user + taskInfo.pti_total_system)
            out.append(RawProc(pid: pid, name: name, cpuNanos: cpuNanos,
                               memBytes: UInt64(taskInfo.pti_resident_size)))
        }
        return out
    }
}

/// Small fixed-size ring buffer for sparkline trend data.
final class TrendBuffer {
    private var values: [Double]
    private var index = 0
    private var filled = 0
    let capacity: Int

    init(capacity: Int = 60) {
        self.capacity = capacity
        values = [Double](repeating: 0, count: capacity)
    }

    func append(_ value: Double) {
        values[index] = value
        index = (index + 1) % capacity
        if filled < capacity { filled += 1 }
    }

    /// Oldest-to-newest ordering.
    var ordered: [Double] {
        guard filled > 0 else { return [] }
        if filled < capacity {
            return Array(values[0..<filled])
        }
        return Array(values[index...] + values[..<index])
    }
}