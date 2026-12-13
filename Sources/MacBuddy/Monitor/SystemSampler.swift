import Foundation
import Darwin
import IOKit.ps
import YarrowCore

struct ProcSample: Identifiable, Hashable, Sendable {
    let pid: Int32
    let name: String
    let path: String
    let group: String        // the app this process belongs to ("Google Chrome", "Xcode", "AlphaHarness"…)
    let cpu: Double          // percent of one core (100 = one core fully busy)
    let memory: Int64        // physical footprint, bytes
    let writeRate: Double    // bytes/second written to disk
    var id: Int32 { pid }
}

struct AppUsage: Identifiable, Hashable, Sendable {
    let group: String
    let cpu: Double
    let memory: Int64
    let writeRate: Double
    let processCount: Int
    let sampleNames: [String]
    var id: String { group }
}

struct Snapshot: Sendable {
    let date: Date
    let cpuTotal: Double        // 0–100, all cores
    let cpuUser: Double
    let cpuSystem: Double
    let memUsed: Int64
    let memTotal: Int64
    let memPressure: Int        // 1 normal, 2 warning, 4 critical
    let swapUsed: Int64
    let thermal: ProcessInfo.ThermalState
    let onBattery: Bool
    let charging: Bool
    let batteryPercent: Int?
    let processes: [ProcSample] // top by CPU, plus top by memory/disk
    let apps: [AppUsage]        // processes aggregated by owning app
    let selfCPU: Double
    let selfMemory: Int64
    let interval: Double        // seconds since previous sample
    let netIn: Double           // bytes/second
    let netOut: Double
    let batteryTempC: Double?
}

/// Samples system-wide and per-process load using cheap kernel calls (no `ps`/`top` subprocesses).
/// Runs on a private utility queue with a tolerant timer so macOS can coalesce wake-ups.
final class SystemSampler: @unchecked Sendable {
    private let queue = DispatchQueue(label: "macbuddy.sampler", qos: .utility)
    private var timer: DispatchSourceTimer?
    private let host = mach_host_self()
    private let timebase: Double = {
        var tb = mach_timebase_info_data_t()
        mach_timebase_info(&tb)
        return Double(tb.numer) / Double(tb.denom)
    }()
    private let pageSize = Int64(vm_kernel_page_size)
    private let ownPID = getpid()

    private var prevTicks: (user: UInt64, sys: UInt64, idle: UInt64, nice: UInt64)?
    private var prevProc: [Int32: (cpuNs: Double, writes: UInt64)] = [:]
    private var prevTime: Double = 0
    private var infoCache: [Int32: (path: String, ppid: Int32)] = [:]
    private var prevNet: (rx: UInt64, tx: UInt64)?
    private var battery: SystemInfo.Battery?
    private var batteryReadAt: Double = 0

    var onSnapshot: ((Snapshot) -> Void)?

    func start(interval: Double) {
        queue.async { [self] in
            timer?.cancel()
            let t = DispatchSource.makeTimerSource(queue: queue)
            t.schedule(deadline: .now(), repeating: interval, leeway: .milliseconds(Int(interval * 200)))
            t.setEventHandler { [weak self] in self?.tick() }
            timer = t
            t.resume()
        }
    }

    func stop() { queue.async { [self] in timer?.cancel(); timer = nil } }

    // MARK: sampling

    private func tick() {
        let now = ProcessInfo.processInfo.systemUptime
        let dt = prevTime == 0 ? 0 : now - prevTime
        prevTime = now

        let (user, sys) = cpuLoad()
        let mem = memory()
        let power = powerState()
        let (procs, apps, selfUsage) = processes(dt: dt, totalCPU: (user + sys) * Double(ProcessInfo.processInfo.activeProcessorCount))
        let net = SystemInfo.networkBytes()
        var netIn = 0.0, netOut = 0.0
        if let p = prevNet, dt > 0, net.rx >= p.rx, net.tx >= p.tx {
            netIn = Double(net.rx - p.rx) / dt
            netOut = Double(net.tx - p.tx) / dt
        }
        prevNet = net
        if now - batteryReadAt > 60 || batteryReadAt == 0 {   // battery data changes slowly
            battery = SystemInfo.battery()
            batteryReadAt = now
        }

        let snap = Snapshot(
            date: Date(), cpuTotal: user + sys, cpuUser: user, cpuSystem: sys,
            memUsed: mem.used, memTotal: Int64(ProcessInfo.processInfo.physicalMemory),
            memPressure: mem.pressure, swapUsed: mem.swap,
            thermal: ProcessInfo.processInfo.thermalState,
            onBattery: power.onBattery, charging: power.charging, batteryPercent: power.percent,
            processes: procs, apps: apps, selfCPU: selfUsage.cpu, selfMemory: selfUsage.memory,
            interval: dt, netIn: netIn, netOut: netOut, batteryTempC: battery?.temperatureC)
        if dt > 0 { onSnapshot?(snap) }
    }

    private func cpuLoad() -> (Double, Double) {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.stride / MemoryLayout<integer_t>.stride)
        let kr = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard kr == KERN_SUCCESS else { return (0, 0) }
        let t = (user: UInt64(info.cpu_ticks.0), sys: UInt64(info.cpu_ticks.1),
                 idle: UInt64(info.cpu_ticks.2), nice: UInt64(info.cpu_ticks.3))
        defer { prevTicks = t }
        guard let p = prevTicks else { return (0, 0) }
        let du = Double(t.user &- p.user + t.nice &- p.nice)
        let ds = Double(t.sys &- p.sys)
        let di = Double(t.idle &- p.idle)
        let total = du + ds + di
        guard total > 0 else { return (0, 0) }
        return (du / total * 100, ds / total * 100)
    }

    private func memory() -> (used: Int64, pressure: Int, swap: Int64) {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)
        let kr = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        var used: Int64 = 0
        if kr == KERN_SUCCESS {
            let app = Int64(stats.internal_page_count) - Int64(stats.purgeable_count)
            used = (app + Int64(stats.wire_count) + Int64(stats.compressor_page_count)) * pageSize
        }
        var level: Int32 = 1
        var size = MemoryLayout<Int32>.size
        sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0)
        var swap = xsw_usage()
        var swapSize = MemoryLayout<xsw_usage>.size
        sysctlbyname("vm.swapusage", &swap, &swapSize, nil, 0)
        return (used, Int(level), Int64(swap.xsu_used))
    }

    private func powerState() -> (onBattery: Bool, charging: Bool, percent: Int?) {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else {
            return (false, false, nil)
        }
        for ps in list {
            guard let d = IOPSGetPowerSourceDescription(blob, ps)?.takeUnretainedValue() as? [String: Any] else { continue }
            let state = d[kIOPSPowerSourceStateKey] as? String
            let charging = d[kIOPSIsChargingKey] as? Bool ?? false
            let pct = d[kIOPSCurrentCapacityKey] as? Int
            return (state == kIOPSBatteryPowerValue, charging, pct)
        }
        return (false, false, nil)
    }

    private func processes(dt: Double, totalCPU: Double) -> ([ProcSample], [AppUsage], (cpu: Double, memory: Int64)) {
        let n = proc_listallpids(nil, 0)
        guard n > 0 else { return ([], [], (0, 0)) }
        var pids = [Int32](repeating: 0, count: Int(n) + 64)
        let got = pids.withUnsafeMutableBufferPointer {
            proc_listallpids($0.baseAddress, Int32($0.count * MemoryLayout<Int32>.size))
        }
        let live = pids.prefix(Int(max(0, got)))
        var next: [Int32: (cpuNs: Double, writes: UInt64)] = [:]
        next.reserveCapacity(live.count)
        var raw: [(pid: Int32, cpu: Double, mem: Int64, write: Double)] = []
        raw.reserveCapacity(live.count)

        for pid in live where pid > 0 {
            guard let u = usage(pid) else { continue }
            next[pid] = (u.cpuNs, u.writes)
            var cpu = 0.0, wr = 0.0
            if dt > 0, let p = prevProc[pid] {
                cpu = max(0, (u.cpuNs - p.cpuNs) / (dt * 1e9) * 100)
                wr = Double(Counter.growth(from: p.writes, to: u.writes) ?? 0) / dt
            }
            raw.append((pid, cpu, u.memory, wr))
        }
        raw += hiddenProcesses(seen: next, shown: raw.reduce(0) { $0 + $1.cpu }, total: totalCPU)
        prevProc = next
        let alive = Set(live)
        forget { !alive.contains($0) }

        let selfRow = raw.first { $0.pid == ownPID }

        // Aggregate everything by owning app, then keep the interesting individual processes.
        var groups: [String: (cpu: Double, mem: Int64, wr: Double, count: Int, names: [String: Double])] = [:]
        for r in raw where r.cpu > 0.05 || r.mem > 50_000_000 || r.write > 100_000 {
            let info = describe(r.pid)
            let g = info.group
            var e = groups[g] ?? (0, 0, 0, 0, [:])
            e.cpu += r.cpu; e.mem += r.mem; e.wr += r.write; e.count += 1
            e.names[info.name, default: 0] += r.cpu
            groups[g] = e
        }
        let apps = groups.map { k, v in
            AppUsage(group: k, cpu: v.cpu, memory: v.mem, writeRate: v.wr, processCount: v.count,
                     sampleNames: v.names.sorted { $0.value > $1.value }.prefix(3).map(\.key))
        }.sorted { $0.cpu > $1.cpu }

        let byCPU = raw.sorted { $0.cpu > $1.cpu }.prefix(20)
        let byMem = raw.sorted { $0.mem > $1.mem }.prefix(10)
        let byDisk = raw.filter { $0.write > 0 }.sorted { $0.write > $1.write }.prefix(5)
        var seen = Set<Int32>()
        var out: [ProcSample] = []
        for r in Array(byCPU) + Array(byMem) + Array(byDisk) where seen.insert(r.pid).inserted {
            let info = describe(r.pid)
            out.append(ProcSample(pid: r.pid, name: info.name, path: info.path, group: info.group,
                                  cpu: r.cpu, memory: r.mem, writeRate: r.write))
        }
        return (out, apps, (selfRow?.cpu ?? 0, selfRow?.mem ?? 0))
    }

    private var prevHidden: (time: Double, cpuNs: [Int32: Double])?

    /// macOS refuses per-process figures for other users' processes, and that includes
    /// WindowServer, mds and the rest of the system. `ps` is allowed to see them, but starting it
    /// costs time, so it only runs while a visible amount of CPU is unaccounted for.
    private func hiddenProcesses(seen: [Int32: (cpuNs: Double, writes: UInt64)], shown: Double, total: Double)
        -> [(pid: Int32, cpu: Double, mem: Int64, write: Double)] {
        guard total - shown > 40, let all = SystemTools.processes() else { prevHidden = nil; return [] }
        let now = ProcessInfo.processInfo.systemUptime
        let hidden = all.filter { seen[$0.key] == nil }
        defer { prevHidden = (now, hidden.mapValues(\.cpuNs)) }
        guard let before = prevHidden, now > before.time else { return [] }
        return hidden.compactMap { pid, p in
            guard let old = before.cpuNs[pid], p.cpuNs > old else { return nil }
            return (pid, (p.cpuNs - old) / ((now - before.time) * 1e9) * 100, p.residentBytes, 0)
        }
    }

    /// Drops cached names of processes that have gone, so a reused pid isn't mislabelled.
    func forget(where gone: (Int32) -> Bool) { infoCache = infoCache.filter { !gone($0.key) } }

    func usage(_ pid: Int32) -> (cpuNs: Double, memory: Int64, writes: UInt64, reads: UInt64)? {
        var info = rusage_info_v4()
        let r = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(pid, RUSAGE_INFO_V4, $0)
            }
        }
        if r == 0 {
            let ns = Double(info.ri_user_time + info.ri_system_time) * timebase
            return (ns, Int64(clamping: info.ri_phys_footprint), info.ri_diskio_byteswritten, info.ri_diskio_bytesread)
        }
        return nil   // another user's process; see hiddenProcesses
    }

    // MARK: process identity

    private func pathAndParent(_ pid: Int32) -> (path: String, ppid: Int32) {
        if let c = infoCache[pid] { return c }
        var buf = [CChar](repeating: 0, count: 4096)
        let len = proc_pidpath(pid, &buf, UInt32(buf.count))
        var path = len > 0 ? String(cString: buf) : ""
        if path.isEmpty {
            var nameBuf = [CChar](repeating: 0, count: 64)
            proc_name(pid, &nameBuf, UInt32(nameBuf.count))
            path = String(cString: nameBuf)
        }
        var bsd = proc_bsdinfo()
        let s = Int32(MemoryLayout<proc_bsdinfo>.size)
        let ppid: Int32 = proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &bsd, s) == s ? Int32(bsd.pbi_ppid) : 1
        infoCache[pid] = (path, ppid)
        return (path, ppid)
    }

    static let terminalHosts: Set<String> = ["Terminal", "iTerm", "iTerm2", "Warp", "Ghostty", "kitty", "Alacritty",
                                             "Visual Studio Code", "Code", "Cursor", "WezTerm", "Hyper"]

    /// Works out which app a process belongs to: its own .app bundle, an Application Support
    /// folder it runs from, or the app that launched it (walking up parent processes).
    /// `fromApp` is false when no app could be found and the group is just the process's own name.
    func describe(_ pid: Int32) -> (name: String, path: String, group: String, fromApp: Bool) {
        let (path, _) = pathAndParent(pid)
        let name = Self.displayName(forExecutable: path)
        if let app = Self.appName(in: path) { return (name, path, app, true) }
        if let r = path.range(of: "/Library/Application Support/") {
            let rest = path[r.upperBound...]
            if let folder = rest.split(separator: "/").first { return (name, path, String(folder), true) }
        }
        var cur = pid
        for _ in 0..<6 {
            let parent = pathAndParent(cur).ppid
            if parent <= 1 { break }
            let pp = pathAndParent(parent).path
            if let app = Self.appName(in: pp) {
                if Self.terminalHosts.contains(app) { return (name, path, "\(name) (from \(app))", true) }
                return (name, path, app, true)
            }
            cur = parent
        }
        // Helpers started by launchd have no useful parent, but macOS knows which app they work for.
        if let owner = SystemTools.responsible(for: pid), owner != pid, let app = Self.appName(in: pathAndParent(owner).path) {
            let label = Self.terminalHosts.contains(app) ? "\(name) (from \(app))" : app
            return (name, path, label, true)
        }
        return (name, path, ProcessCatalog.lookup(name)?.friendly ?? name, false)
    }

    /// Tools installed as ".../claude/versions/2.1.337" get named after the tool, not the version.
    static func displayName(forExecutable path: String) -> String {
        let parts = path.split(separator: "/").map(String.init)
        guard let last = parts.last else { return path }
        let looksLikeVersion = last.allSatisfy { $0.isNumber || $0 == "." || $0 == "-" } && last.contains(where: \.isNumber)
        guard looksLikeVersion else { return last }
        let generic: Set<String> = ["versions", "bin", "current", "libexec"]
        return parts.dropLast().reversed().first { comp in
            !generic.contains(comp) && !comp.allSatisfy { $0.isNumber || $0 == "." || $0 == "-" }
        }.map { $0.prefix(1).uppercased() + $0.dropFirst() } ?? last
    }

    /// "/Applications/Google Chrome.app/Contents/…/Helper" → "Google Chrome" (outermost bundle wins).
    static func appName(in path: String) -> String? {
        guard let r = path.range(of: ".app/") ?? (path.hasSuffix(".app") ? path.range(of: ".app") : nil) else { return nil }
        let prefix = path[..<r.lowerBound]
        guard let slash = prefix.lastIndex(of: "/") else { return nil }
        let name = String(prefix[prefix.index(after: slash)...])
        if path.hasPrefix("/System/Library/") && !path.hasPrefix("/System/Library/CoreServices/") { return nil }
        return name.isEmpty ? nil : name
    }
}
