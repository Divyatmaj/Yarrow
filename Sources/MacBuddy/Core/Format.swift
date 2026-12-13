import Foundation

enum Format {
    private static let byteFormatter: ByteCountFormatter = {
        let f = ByteCountFormatter()
        f.countStyle = .file
        f.allowedUnits = [.useKB, .useMB, .useGB, .useTB]
        return f
    }()

    static func bytes(_ value: Int64) -> String {
        byteFormatter.string(fromByteCount: max(0, value))
    }

    /// Memory in binary units, so it matches Activity Monitor and "16 GB" reads as 16 GB.
    static func memory(_ value: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: max(0, value), countStyle: .memory)
    }

    /// Bytes from a calculation. Unlike Int64(), never crashes on a value that doesn't fit.
    static func wholeBytes(_ value: Double) -> Int64 { Int64(exactly: value.rounded()) ?? 0 }

    static func percent(_ value: Double, digits: Int = 0) -> String {
        String(format: "%.\(digits)f%%", value)
    }

    private static let relative: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .full
        return f
    }()

    static func ago(_ date: Date?) -> String {
        guard let date else { return "never" }
        return relative.localizedString(for: date, relativeTo: Date())
    }

    static func time(_ date: Date) -> String {
        date.formatted(date: .abbreviated, time: .shortened)
    }

    static func shortPath(_ url: URL) -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let p = url.path
        return p.hasPrefix(home) ? "~" + p.dropFirst(home.count) : p
    }
}

extension URL {
    static var home: URL { FileManager.default.homeDirectoryForCurrentUser }
    func sub(_ path: String) -> URL { appendingPathComponent(path) }
}
