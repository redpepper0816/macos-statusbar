import Foundation

enum Format {

    static func bytes(_ value: UInt64) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .memory
        formatter.allowedUnits = [.useKB, .useMB, .useGB, .useTB]
        formatter.isAdaptive = true
        return formatter.string(fromByteCount: Int64(value))
    }

    static func bytesCompact(_ value: UInt64) -> String {
        // Shorter form for the menu bar (e.g. 1.2G, 340K).
        let units: [(String, Double)] = [("T", 1e12), ("G", 1e9), ("M", 1e6), ("K", 1e3)]
        let v = Double(value)
        for (suffix, scale) in units where v >= scale {
            let scaled = v / scale
            let str = scaled >= 100 ? String(format: "%.0f", scaled)
                                    : (scaled >= 10 ? String(format: "%.1f", scaled)
                                                    : String(format: "%.1f", scaled))
            return str + suffix
        }
        return "\(Int(v))B"
    }

    static func rate(_ bytesPerSec: Double) -> String {
        let value = UInt64(max(bytesPerSec, 0))
        return bytesCompact(value) + "/s"
    }

    static func rateCompact(_ bytesPerSec: Double) -> String {
        bytesCompact(UInt64(max(bytesPerSec, 0)))
    }

    static func percent(_ fraction: Double) -> String {
        String(format: "%.0f%%", min(max(fraction, 0), 1) * 100)
    }

    static func percent1(_ fraction: Double) -> String {
        String(format: "%.1f%%", min(max(fraction, 0), 1) * 100)
    }

    static func uptime(_ interval: TimeInterval) -> String {
        let total = Int(interval)
        let days = total / 86400
        let hours = (total % 86400) / 3600
        let minutes = (total % 3600) / 60
        if days > 0 { return "\(days)天 \(hours)小时 \(minutes)分" }
        if hours > 0 { return "\(hours)小时 \(minutes)分" }
        return "\(minutes)分"
    }
}