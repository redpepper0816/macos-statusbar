import Foundation
import Darwin
import IOKit

struct CoreSample {
    var used: Double   // 0...1
}

struct MemBreakdown {
    var total: UInt64
    var app: UInt64
    var wired: UInt64
    var compressed: UInt64
    var cached: UInt64
    var free: UInt64
    var swapUsed: UInt64
    var swapTotal: UInt64
    var usedPercent: Double
    var pressurePercent: Double
}

struct ProcInfo {
    var pid: Int32
    var name: String
    var cpu: Double     // percent of one core (can exceed 100)
    var memBytes: UInt64
}

struct NetSample {
    var downBytesPerSec: Double
    var upBytesPerSec: Double
}

struct DiskSample {
    var total: UInt64
    var free: UInt64
    var usedPercent: Double
}

struct DiskIORate {
    var readBytesPerSec: Double
    var writeBytesPerSec: Double
}

/// Collects system statistics from Mach / sysctl / IOKit APIs.
final class SystemMonitor {

    private var prevCPU: [UInt64] = []      // per-core: total ticks
    private var prevCPUIdle: [UInt64] = []
    private var prevNetIn: UInt64 = 0
    private var prevNetOut: UInt64 = 0
    private var prevNetTime: Date?
    private var prevDiskRead: UInt64 = 0
    private var prevDiskWrite: UInt64 = 0
    private var prevDiskTime: Date?

    private var pageSize: UInt64 {
        UInt64(vm_kernel_page_size)
    }

    init() {
        _ = sampleCPU()  // prime counters
        _ = sampleNet()
        _ = sampleDiskIO()
    }

    // MARK: - CPU

    /// Returns pinned load percentages per core (0...1) plus overall.
    func sampleCPU() -> (cores: [Double], overall: Double) {
        var cpuCount: natural_t = 0
        var info: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0

        let result = host_processor_info(mach_host_self(),
                                         PROCESSOR_CPU_LOAD_INFO,
                                         &cpuCount,
                                         &info,
                                         &infoCount)
        guard result == KERN_SUCCESS, let info = info else {
            return ([], 0)
        }
        defer {
            vm_deallocate(mach_task_self_,
                          vm_address_t(UInt(bitPattern: info)),
                          vm_size_t(Int(infoCount) * MemoryLayout<integer_t>.stride))
        }

        let stateCount = Int(CPU_STATE_MAX)
        var coreLoads: [Double] = []
        var usedSamples: [UInt64] = []
        var idleSamples: [UInt64] = []

        for core in 0..<Int(cpuCount) {
            let base = core * stateCount
            let user = UInt64(info[base + Int(CPU_STATE_USER)])
            let sys = UInt64(info[base + Int(CPU_STATE_SYSTEM)])
            let nice = UInt64(info[base + Int(CPU_STATE_NICE)])
            let idle = UInt64(info[base + Int(CPU_STATE_IDLE)])

            let used = user + sys + nice
            usedSamples.append(used)
            idleSamples.append(idle)

            var load = 0.0
            if core < prevCPU.count {
                let dUsed = Double(used &- prevCPU[core])
                let dIdle = Double(idle &- prevCPUIdle[core])
                let dTotal = dUsed + dIdle
                load = dTotal > 0 ? dUsed / dTotal : 0
            }
            coreLoads.append(min(max(load, 0), 1))
        }

        prevCPU = usedSamples
        prevCPUIdle = idleSamples

        let overall = coreLoads.isEmpty ? 0 : coreLoads.reduce(0, +) / Double(coreLoads.count)
        return (coreLoads, overall)
    }

    // MARK: - Memory

    func sampleMemory() -> MemBreakdown {
        var stats = vm_statistics64_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &stats) { ptr -> kern_return_t in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { rebound in
                host_statistics64(mach_host_self(), HOST_VM_INFO64, rebound, &count)
            }
        }
        guard result == KERN_SUCCESS else {
            return MemBreakdown(total: physicalMemory(), app: 0, wired: 0, compressed: 0,
                                cached: 0, free: 0, swapUsed: 0, swapTotal: 0,
                                usedPercent: 0, pressurePercent: 0)
        }

        let ps = pageSize
        let active = UInt64(stats.active_count) * ps
        let wired = UInt64(stats.wire_count) * ps
        let compressed = UInt64(stats.compressor_page_count) * ps
        let purgeable = UInt64(stats.purgeable_count) * ps
        let speculative = UInt64(stats.speculative_count) * ps
        let free = UInt64(stats.free_count) * ps

        let total = physicalMemory()
        // Match Activity Monitor's accounting: App memory is the active
        // (recently used) footprint only. Inactive pages are reclaimable and
        // counting them here inflates the figure considerably.
        let app = active
        let cached = purgeable + speculative
        let used = app + wired + compressed

        let usedPercent = total > 0 ? min(Double(used) / Double(total), 1.0) : 0
        // Memory pressure signal: wired + compressed vs total tends to track real pressure.
        let pressure = total > 0 ? min(Double(wired + compressed) / Double(total), 1.0) : 0

        let swap = readSwap()

        return MemBreakdown(total: total, app: app, wired: wired, compressed: compressed,
                            cached: cached, free: free,
                            swapUsed: swap.used, swapTotal: swap.total,
                            usedPercent: usedPercent, pressurePercent: pressure)
    }

    private func physicalMemory() -> UInt64 {
        var size: UInt64 = 0
        var len = MemoryLayout<UInt64>.size
        sysctlbyname("hw.memsize", &size, &len, nil, 0)
        return size
    }

    private func readSwap() -> (used: UInt64, total: UInt64) {
        var usage = xsw_usage()
        var len = MemoryLayout<xsw_usage>.size
        let rc = sysctlbyname("vm.swapusage", &usage, &len, nil, 0)
        guard rc == 0 else { return (0, 0) }
        return (usage.xsu_used, usage.xsu_total)
    }

    // MARK: - Network

    func sampleNet() -> NetSample {
        var totalIn: UInt64 = 0
        var totalOut: UInt64 = 0

        var ifaddrPtr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddrPtr) == 0, let first = ifaddrPtr else {
            return NetSample(downBytesPerSec: 0, upBytesPerSec: 0)
        }
        defer { freeifaddrs(ifaddrPtr) }

        var ptr: UnsafeMutablePointer<ifaddrs>? = first
        while let cur = ptr {
            let ifa = cur.pointee
            if let addr = ifa.ifa_addr, addr.pointee.sa_family == UInt8(AF_LINK) {
                let name = String(cString: ifa.ifa_name)
                // Skip loopback and virtual/tunnel interfaces.
                if name != "lo0" && !name.hasPrefix("utun") && !name.hasPrefix("llw")
                    && !name.hasPrefix("awdl") && !name.hasPrefix("bridge")
                    && !name.hasPrefix("gif") && !name.hasPrefix("stf") {
                    if let data = ifa.ifa_data {
                        let networkData = data.assumingMemoryBound(to: if_data.self).pointee
                        totalIn += UInt64(networkData.ifi_ibytes)
                        totalOut += UInt64(networkData.ifi_obytes)
                    }
                }
            }
            ptr = ifa.ifa_next
        }

        let now = Date()
        var down = 0.0
        var up = 0.0
        if let lastTime = prevNetTime {
            let dt = now.timeIntervalSince(lastTime)
            if dt > 0.1 {
                down = Double(totalIn &- prevNetIn) / dt
                up = Double(totalOut &- prevNetOut) / dt
            }
        }
        prevNetIn = totalIn
        prevNetOut = totalOut
        prevNetTime = now

        return NetSample(downBytesPerSec: max(down, 0), upBytesPerSec: max(up, 0))
    }

    // MARK: - Disk capacity

    func sampleDisk() -> DiskSample {
        let url = URL(fileURLWithPath: "/")
        let keys: Set<URLResourceKey> = [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey]
        guard let values = try? url.resourceValues(forKeys: keys),
              let total = values.volumeTotalCapacity, total > 0 else {
            return DiskSample(total: 0, free: 0, usedPercent: 0)
        }
        let totalBytes = UInt64(total)
        let free = UInt64(values.volumeAvailableCapacityForImportantUsage ?? 0)
        let used = totalBytes > 0 ? Double(totalBytes - min(free, totalBytes)) / Double(totalBytes) : 0
        return DiskSample(total: totalBytes, free: free, usedPercent: min(max(used, 0), 1))
    }

    // MARK: - Disk I/O (optional extra detail)

    func sampleDiskIO() -> DiskIORate {
        var read: UInt64 = 0
        var write: UInt64 = 0
        if let stats = readDiskStats() {
            read = stats.read
            write = stats.write
        }
        let now = Date()
        var rRate = 0.0
        var wRate = 0.0
        if let last = prevDiskTime {
            let dt = now.timeIntervalSince(last)
            if dt > 0.1 {
                rRate = Double(read &- prevDiskRead) / dt
                wRate = Double(write &- prevDiskWrite) / dt
            }
        }
        prevDiskRead = read
        prevDiskWrite = write
        prevDiskTime = now
        return DiskIORate(readBytesPerSec: max(rRate, 0), writeBytesPerSec: max(wRate, 0))
    }

    private func readDiskStats() -> (read: UInt64, write: UInt64)? {
        var iterator: io_iterator_t = 0
        let matching = IOServiceMatching("IOBlockStorageDriver")
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else {
            return nil
        }
        defer { IOObjectRelease(iterator) }

        var totalRead: UInt64 = 0
        var totalWrite: UInt64 = 0
        var service = IOIteratorNext(iterator)
        while service != 0 {
            defer {
                IOObjectRelease(service)
                service = IOIteratorNext(iterator)
            }
            guard let props = readProperties(service),
                  let stats = props["Statistics"] as? [String: Any] else { continue }
            if let r = stats["Bytes (Read)"] as? UInt64 { totalRead += r }
            if let w = stats["Bytes (Write)"] as? UInt64 { totalWrite += w }
        }
        return (totalRead, totalWrite)
    }

    private func readProperties(_ service: io_registry_entry_t) -> [String: Any]? {
        var props: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(service, &props, kCFAllocatorDefault, 0) == KERN_SUCCESS,
              let dict = props?.takeRetainedValue() as? [String: Any] else {
            return nil
        }
        return dict
    }

    // MARK: - Load & uptime

    func loadAverages() -> (one: Double, five: Double, fifteen: Double) {
        var loads = [Double](repeating: 0, count: 3)
        if getloadavg(&loads, 3) == 3 {
            return (loads[0], loads[1], loads[2])
        }
        return (0, 0, 0)
    }

    func uptime() -> TimeInterval {
        var boot = timeval()
        var len = MemoryLayout<timeval>.size
        var mib: [Int32] = [CTL_KERN, KERN_BOOTTIME]
        let rc = sysctl(&mib, 2, &boot, &len, nil, 0)
        guard rc == 0, boot.tv_sec != 0 else { return 0 }
        return Date().timeIntervalSince1970 - Double(boot.tv_sec)
    }

    // MARK: - Processes

    /// Lists processes via libproc. CPU is delta-based, so call repeatedly on a timer.
    func sampleProcesses(topN: Int) -> [ProcInfo] {
        let pidCount = proc_listallpids(nil, 0)
        guard pidCount > 0 else { return [] }
        var pids = [pid_t](repeating: 0, count: Int(pidCount))
        let actual = proc_listallpids(&pids, Int32(Int(pidCount) * MemoryLayout<pid_t>.size))
        guard actual > 0 else { return [] }

        var results: [ProcInfo] = []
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
            let name = nameLen > 0 ? String(cString: nameBuffer) : "pid \(pid)"
            if name.isEmpty { continue }

            let cpuTimeNs = Double(taskInfo.pti_total_user + taskInfo.pti_total_system)
            let memBytes = UInt64(taskInfo.pti_resident_size)

            results.append(ProcInfo(pid: pid, name: name, cpu: cpuTimeNs, memBytes: memBytes))
        }

        // cpu field currently holds raw cpu-time nanos; convert to percent in diffProcesses.
        return Array(results.sorted { $0.memBytes > $1.memBytes }.prefix(max(topN * 4, 20)))
    }
}