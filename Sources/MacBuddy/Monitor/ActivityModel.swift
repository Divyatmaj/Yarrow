import AppKit
import Observation
import YarrowCore

struct ProcessRow: Identifiable, Hashable, Sendable {
    let pid: Int32
    let name: String
    let path: String
    let cpu: Double         // percent of one core
    let memory: Int64
    let readRate: Double?   // nil when macOS doesn't share it
    let writeRate: Double?
    let mine: Bool          // runs as this user, so exact figures are available and it can be stopped
    var id: Int32 { pid }
}

struct ActivityGroup: Identifiable, Sendable {
    let name: String
    let bundlePath: String?
    let processes: [ProcessRow]
    let cpu: Double
    let memory: Int64
    let readRate: Double
    let writeRate: Double
    var id: String { name }
    var isSystem: Bool { name == ActivityScanner.systemGroup }

    init(name: String, bundlePath: String?, processes: [ProcessRow]) {
        self.name = name; self.bundlePath = bundlePath; self.processes = processes
        cpu = processes.reduce(0) { $0 + $1.cpu }
        memory = processes.reduce(0) { $0 + $1.memory }
        readRate = processes.reduce(0) { $0 + ($1.readRate ?? 0) }
        writeRate = processes.reduce(0) { $0 + ($1.writeRate ?? 0) }
    }
}

/// Reads every process, not just the busy ones. Heavier than the background monitor, so it only
/// runs while the Activity page is on screen. Use from one queue.
final class ActivityScanner {
    static let systemGroup = "macOS services"

    private let reader = SystemSampler()   // never started; used for its process lookups
    private var previous: (time: Double, cpuNs: [Int32: Double], disk: [Int32: (read: UInt64, write: UInt64)])?
    private var footprints: (time: Double, bytes: [Int32: Int64])?

    func scan(fresh: Bool) -> [ActivityGroup] {
        let now = ProcessInfo.processInfo.systemUptime
        // `top` is the only source for system processes' real footprint, but it is slow.
        if fresh || footprints.map({ now - $0.time > 30 }) ?? true {
            footprints = SystemTools.footprints().map { (now, $0) }
        }
        let all = SystemTools.processes() ?? [:]
        let time = ProcessInfo.processInfo.systemUptime
        let dt = previous.map { time - $0.time } ?? 0
        var cpuNs: [Int32: Double] = [:]
        var disk: [Int32: (read: UInt64, write: UInt64)] = [:]
        var groups: [String: (bundle: String?, rows: [ProcessRow])] = [:]

        for (pid, listed) in all where pid > 0 {
            let exact = reader.usage(pid)
            let ns = exact?.cpuNs ?? listed.cpuNs
            cpuNs[pid] = ns
            if let exact { disk[pid] = (exact.reads, exact.writes) }
            var cpu = 0.0
            if dt > 0, let old = previous?.cpuNs[pid] { cpu = max(0, (ns - old) / (dt * 1e9) * 100) }
            func rate(_ new: UInt64?, _ old: UInt64?) -> Double? {
                guard let new else { return nil }
                guard dt > 0, let old else { return 0 }
                return Double(Counter.growth(from: old, to: new) ?? 0) / dt
            }
            let before = previous?.disk[pid]
            let info = reader.describe(pid)
            guard !info.name.isEmpty else { continue } // ended while we were looking
            let system = info.path.hasPrefix("/System/Library/CoreServices/") && !info.path.contains("/Finder.app/")
                || !info.fromApp && Self.isSystemPath(info.path)
            let key = system ? Self.systemGroup : info.group
            groups[key, default: (nil, [])].rows.append(ProcessRow(
                pid: pid, name: info.name, path: info.path, cpu: cpu,
                memory: exact?.memory ?? footprints?.bytes[pid] ?? listed.residentBytes,
                readRate: rate(exact?.reads, before?.read), writeRate: rate(exact?.writes, before?.write),
                mine: exact != nil))
            if !system, groups[key]?.bundle == nil, let path = Self.bundlePath(in: info.path),
               SystemSampler.appName(in: info.path) == key {
                groups[key]?.bundle = path
            }
        }
        previous = (time, cpuNs, disk)
        reader.forget { cpuNs[$0] == nil }
        return groups.map { ActivityGroup(name: $0.key, bundlePath: $0.value.bundle, processes: $0.value.rows) }
    }

    static func isSystemPath(_ path: String) -> Bool {
        !path.hasPrefix("/") || ["/System/", "/usr/libexec/", "/usr/sbin/", "/usr/bin/", "/sbin/", "/bin/", "/Library/Apple/"]
            .contains(where: path.hasPrefix)
    }

    /// "/Applications/A.app/Contents/…/B.app/…" → "/Applications/A.app"
    static func bundlePath(in path: String) -> String? {
        path.range(of: ".app/").map { String(path[..<$0.lowerBound]) + ".app" }
    }
}

@MainActor @Observable
final class ActivityModel {
    enum Sort: String, CaseIterable { case memory = "Memory", cpu = "CPU", disk = "Disk", name = "App" }

    private(set) var groups: [ActivityGroup] = []
    private(set) var updated: Date?
    private(set) var isLoading = false
    private(set) var diskUse: [String: String] = [:]
    var sort = Sort.memory
    var search = ""
    var open: Set<String> = []
    var message: String?
    var interval = 2.0 { didSet { if timer != nil { start() } } }
    var isPaused = false

    @ObservationIgnored private let scanner = ActivityScanner()
    @ObservationIgnored private let queue = DispatchQueue(label: "activity.scan", qos: .utility)
    @ObservationIgnored private var timer: Timer?

    var processCount: Int { groups.reduce(0) { $0 + $1.processes.count } }

    /// Matching groups in order. A search that hits a process keeps only the matching processes.
    var visible: [ActivityGroup] {
        let term = search.trimmingCharacters(in: .whitespaces)
        let found = term.isEmpty ? groups : groups.compactMap { g in
            if g.name.localizedCaseInsensitiveContains(term) { return g }
            let hits = g.processes.filter { $0.name.localizedCaseInsensitiveContains(term) || String($0.pid) == term }
            return hits.isEmpty ? nil : ActivityGroup(name: g.name, bundlePath: g.bundlePath, processes: hits)
        }
        return found.sorted { a, b in
            switch sort {
            case .memory where a.memory != b.memory: a.memory > b.memory
            case .cpu where a.cpu != b.cpu: a.cpu > b.cpu
            case .disk where a.readRate + a.writeRate != b.readRate + b.writeRate: a.readRate + a.writeRate > b.readRate + b.writeRate
            default: a.name.localizedStandardCompare(b.name) == .orderedAscending
            }
        }
    }

    func sorted(_ rows: [ProcessRow]) -> [ProcessRow] {
        rows.sorted { a, b in
            switch sort {
            case .cpu where a.cpu != b.cpu: a.cpu > b.cpu
            case .disk where (a.readRate ?? 0) + (a.writeRate ?? 0) != (b.readRate ?? 0) + (b.writeRate ?? 0):
                (a.readRate ?? 0) + (a.writeRate ?? 0) > (b.readRate ?? 0) + (b.writeRate ?? 0)
            case .name where a.name != b.name: a.name.localizedStandardCompare(b.name) == .orderedAscending
            default: a.memory != b.memory ? a.memory > b.memory : a.pid < b.pid
            }
        }
    }

    func start() {
        timer?.invalidate()
        let t = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !self.isPaused,
                      NSApp.windows.contains(where: { isMainWindow($0) && $0.occlusionState.contains(.visible) }) else { return }
                self.reload(fresh: false)
            }
        }
        t.tolerance = interval * 0.1
        RunLoop.main.add(t, forMode: .common)
        timer = t
        reload(fresh: false)
    }

    func stop() { timer?.invalidate(); timer = nil }

    func reload(fresh: Bool) {
        guard !isLoading else { return }
        isLoading = true
        let first = groups.isEmpty
        queue.async { [scanner] in
            if first { _ = scanner.scan(fresh: false); Thread.sleep(forTimeInterval: 0.6) } // CPU needs two looks
            let found = scanner.scan(fresh: fresh)
            DispatchQueue.main.async {
                self.groups = found
                self.updated = Date()
                self.isLoading = false
            }
        }
    }

    func toggle(_ group: ActivityGroup) {
        if open.remove(group.id) != nil { return }
        open.insert(group.id)
        measureDisk(group)
    }

    /// The app itself plus its folders in Application Support, Caches and Logs. Containers are left
    /// out because reading them makes macOS ask for permission.
    private func measureDisk(_ group: ActivityGroup) {
        guard let bundle = group.bundlePath, diskUse[group.id] == nil, !bundle.hasPrefix("/System/") else { return }
        diskUse[group.id] = "Measuring its size on disk…"
        Task {
            diskUse[group.id] = await DiskWalker.background {
                let app = DiskWalker.size(of: bundle)
                var names: Set<String> = [group.name]
                if let id = Bundle(path: bundle)?.bundleIdentifier { names.insert(id) }
                var data: Int64 = 0, caches: Int64 = 0
                for name in names {
                    data += DiskWalker.size(of: URL.home.sub("Library/Application Support/\(name)"))
                        + DiskWalker.size(of: URL.home.sub("Library/Logs/\(name)"))
                    caches += DiskWalker.size(of: URL.home.sub("Library/Caches/\(name)"))
                }
                return "On disk: app \(Format.bytes(app)), data \(Format.bytes(data)), caches \(Format.bytes(caches))"
            }
        }
    }

    // MARK: stopping things

    func canQuit(_ g: ActivityGroup) -> Bool {
        guard let bundle = g.bundlePath, !bundle.hasSuffix("/Finder.app"), bundle != Bundle.main.bundlePath else { return false }
        return !running(bundle).isEmpty
    }

    private func running(_ bundle: String) -> [NSRunningApplication] {
        NSWorkspace.shared.runningApplications.filter { $0.bundleURL?.path == bundle }
    }

    /// Asks the app to quit the normal way, so it can offer to save.
    func quit(_ g: ActivityGroup) {
        guard canQuit(g), let bundle = g.bundlePath else { return }
        let asked = running(bundle).map { $0.terminate() }
        message = asked.contains(true) ? "Asked \(g.name) to quit. It may ask you to save first." : "\(g.name) didn't accept the request to quit."
    }

    func canStop(_ p: ProcessRow, in g: ActivityGroup) -> Bool { p.mine && !g.isSystem && p.pid != getpid() }

    func stop(_ p: ProcessRow) {
        // The pid may have been handed to a different program since the list was drawn.
        var buffer = [CChar](repeating: 0, count: 4096)
        let length = proc_pidpath(p.pid, &buffer, UInt32(buffer.count))
        guard length > 0, String(cString: buffer) == p.path else { message = "\(p.name) has already ended."; return }
        message = kill(p.pid, SIGTERM) == 0 ? "Asked \(p.name) (\(p.pid)) to stop." : "macOS didn't allow stopping \(p.name)."
    }
}
