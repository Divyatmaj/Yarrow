import Foundation

/// One fact about the Mac, together with where it came from.
public struct Reading: Identifiable, Codable, Sendable {
    public enum Kind: String, Codable, Sendable {
        /// Shown as the system reported it, apart from units and rounding for display.
        case reported
        /// Worked out by Yarrow from reported values. `raw` holds the inputs.
        case calculated
        /// Could not be read. `raw` holds the reason. Yarrow never fills in a guess.
        case unavailable
    }

    public enum Group: String, Codable, Sendable, CaseIterable {
        case system = "System", cpu = "Processor", memory = "Memory"
        case battery = "Battery", storage = "Storage", heat = "Heat and power"
    }

    public let id: String
    public let group: Group
    public let label: String
    public let value: String
    /// Unrounded value or inputs, exactly as read.
    public let raw: String
    public let source: String
    public let kind: Kind
    public let note: String?
    public let readAt: Date
    /// 0...1 for values that are a share of a whole.
    public let fraction: Double?

    public init(_ id: String, _ group: Group, _ label: String, _ value: String, raw: String,
                source: String, kind: Kind = .reported, note: String? = nil, fraction: Double? = nil) {
        self.id = id; self.group = group; self.label = label; self.value = value
        self.raw = raw; self.source = source; self.kind = kind; self.note = note
        self.readAt = Date()
        self.fraction = fraction.map { min(max($0, 0), 1) }
    }

    public static func missing(_ id: String, _ group: Group, _ label: String,
                               why: String, source: String) -> Reading {
        Reading(id, group, label, "not available", raw: why, source: source, kind: .unavailable)
    }
}

public enum ReadingFormat {
    /// Binary units, as macOS uses for memory.
    public static func gib(_ bytes: UInt64) -> String {
        String(format: "%.2f GB", Double(bytes) / 1_073_741_824)
    }
    /// Decimal units, as macOS uses for storage.
    public static func gb(_ bytes: UInt64) -> String {
        let value = Double(bytes) / 1e9
        return value >= 1000 ? String(format: "%.2f TB", value / 1000) : String(format: "%.1f GB", value)
    }
    public static func percent(_ fraction: Double) -> String { String(format: "%.1f%%", fraction * 100) }
    public static func duration(_ seconds: Int) -> String {
        let d = seconds / 86400, h = seconds % 86400 / 3600, m = seconds % 3600 / 60
        return [(d, "d"), (h, "h"), (m, "m")].filter { $0.0 > 0 || $0.1 == "m" }
            .map { "\($0.0)\($0.1)" }.joined(separator: " ")
    }
}
