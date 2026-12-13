import Foundation

/// Facts about other users' processes (mostly macOS itself) that the kernel only gives to
/// Apple's own privileged tools.
public enum SystemTools {
    public struct Process: Equatable, Sendable {
        public let cpuNs: Double
        public let residentBytes: Int64
    }

    /// Every process, from `ps`. CPU time is in steps of 10 ms.
    public static func processes() -> [Int32: Process]? {
        Shell.text("/bin/ps", ["-axo", "pid=,rss=,time="]).map(parsePS)
    }

    static func parsePS(_ text: String) -> [Int32: Process] {
        var out: [Int32: Process] = [:]
        for line in text.split(separator: "\n") {
            let f = line.split(separator: " ")
            guard f.count == 3, let pid = Int32(f[0]), let rss = Int64(f[1]), let s = seconds(String(f[2])) else { continue }
            out[pid] = Process(cpuNs: s * 1e9, residentBytes: rss * 1024)
        }
        return out
    }

    /// "[[days-]hours:]minutes:seconds.hundredths"
    static func seconds(_ text: String) -> Double? {
        var rest = Substring(text), days = 0.0
        if let dash = rest.firstIndex(of: "-") {
            guard let d = Double(rest[..<dash]) else { return nil }
            days = d; rest = rest[rest.index(after: dash)...]
        }
        var total = 0.0
        for part in rest.split(separator: ":", omittingEmptySubsequences: false) {
            guard let v = Double(part) else { return nil }
            total = total * 60 + v
        }
        return days * 86_400 + total
    }

    /// Memory footprint of every process, from `top`, which rounds it. Takes about half a second.
    public static func footprints() -> [Int32: Int64]? {
        Shell.text("/usr/bin/top", ["-l", "1", "-stats", "pid,mem"]).map(parseTop)
    }

    static func parseTop(_ text: String) -> [Int32: Int64] {
        var out: [Int32: Int64] = [:]
        var inTable = false
        for line in text.split(separator: "\n") {
            let f = line.split(separator: " ")
            if f.first == "PID" { inTable = true; continue }
            guard inTable, f.count >= 2, let pid = Int32(f[0]) else { continue }
            // "310M", with + or - added when it changed
            let field = f[1].trimmingCharacters(in: CharacterSet(charactersIn: "+-"))
            let scale: [Character: Int64] = ["B": 1, "K": 1 << 10, "M": 1 << 20, "G": 1 << 30]
            guard let unit = field.last, let s = scale[unit], let n = Double(field.dropLast()) else { continue }
            out[pid] = Int64(n * Double(s))
        }
        return out
    }

    private typealias ResponsibleFunction = @convention(c) (Int32) -> Int32
    private static let responsibleFunction: ResponsibleFunction? = {
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_get_pid_responsible_for_pid") else { return nil }
        return unsafeBitCast(symbol, to: ResponsibleFunction.self)
    }()

    /// The process macOS holds responsible for this one, e.g. Safari for its web content helpers.
    /// Not a documented call, so it is looked up at run time and simply absent if Apple removes it.
    public static func responsible(for pid: Int32) -> Int32? {
        guard let owner = responsibleFunction?(pid), owner > 0 else { return nil }
        return owner
    }
}
