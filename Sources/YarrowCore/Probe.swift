import Foundation
import IOKit
import IOKit.ps

/// Takes readings. Not thread-safe: use one probe from one queue.
public final class Probe {
    private let smc = SMC()
    private var cpuKeys: [String] = [], gpuKeys: [String] = [], batteryKeys: [String] = []
    private var previous: [Kernel.Ticks]?
    private let clusters: [String: [Int]]
    private var slow: (at: Date, readings: [Reading])?

    public init() {
        clusters = Self.readClusters()
        if let smc {
            let keys = smc.keys(prefixes: ["Tp", "Te", "Tg", "TB"])
            cpuKeys = keys.filter { $0.hasPrefix("Tp") || $0.hasPrefix("Te") }
            gpuKeys = keys.filter { $0.hasPrefix("Tg") }
            batteryKeys = keys.filter { $0.hasPrefix("TB") && $0.hasSuffix("T") }
        }
        previous = Kernel.cpuTicks()
    }

    /// CPU use covers the time since the previous call, so leave a gap between calls.
    public func read() -> [Reading] {
        system() + cpu() + memory() + battery() + storage() + heat()
    }

    // MARK: System

    private func system() -> [Reading] {
        var out: [Reading] = []
        func plain(_ id: String, _ label: String, _ key: String, prefix: String = "") {
            if let v = Kernel.string(key) {
                out.append(Reading(id, .system, label, prefix + v, raw: v, source: "sysctl \(key)"))
            } else {
                out.append(.missing(id, .system, label, why: "sysctl returned nothing", source: "sysctl \(key)"))
            }
        }
        plain("os", "macOS", "kern.osproductversion")
        plain("model", "Model", "hw.model")
        plain("kernel", "Kernel", "kern.osrelease", prefix: "Darwin ")
        if let boot = Kernel.structure("kern.boottime", timeval()) {
            let seconds = Int(Date().timeIntervalSince1970) - Int(boot.tv_sec)
            out.append(Reading("uptime", .system, "Uptime", ReadingFormat.duration(seconds),
                               raw: "booted at \(boot.tv_sec) (Unix time)", source: "sysctl kern.boottime",
                               kind: .calculated, note: "The time now minus the boot time. Sleep counts."))
        }
        return out
    }

    // MARK: Processor

    private static func readClusters() -> [String: [Int]] {
        let cpus = IORegistryEntryFromPath(kIOMainPortDefault, "IODeviceTree:/cpus")
        guard cpus != 0 else { return [:] }
        defer { IOObjectRelease(cpus) }
        var iterator: io_iterator_t = 0
        guard IORegistryEntryGetChildIterator(cpus, "IODeviceTree", &iterator) == KERN_SUCCESS else { return [:] }
        defer { IOObjectRelease(iterator) }
        var result: [String: [Int]] = [:]
        while case let cpu = IOIteratorNext(iterator), cpu != 0 {
            defer { IOObjectRelease(cpu) }
            func property(_ key: String) -> Any? {
                IORegistryEntryCreateCFProperty(cpu, key as CFString, nil, 0)?.takeRetainedValue()
            }
            guard let type = property("cluster-type") as? Data, let id = property("logical-cpu-id") as? Int else { continue }
            result[String(decoding: type.prefix(while: { $0 != 0 }), as: UTF8.self), default: []].append(id)
        }
        return result
    }

    private func cpu() -> [Reading] {
        var out: [Reading] = []
        let chip = Kernel.string("machdep.cpu.brand_string") ?? "unknown"
        let cores = Kernel.integer("hw.physicalcpu") ?? 0
        out.append(Reading("chip", .cpu, "Chip", "\(chip), \(cores) cores", raw: "\(chip); hw.physicalcpu = \(cores)",
                           source: "sysctl machdep.cpu.brand_string, hw.physicalcpu"))

        let source = "Mach host_processor_info"
        if let now = Kernel.cpuTicks(), let before = previous {
            func add(_ id: String, _ label: String, _ cores: [Int]?) {
                let (busy, total) = Kernel.busy(from: before, to: now, cores: cores)
                guard total > 0 else {
                    out.append(.missing(id, .cpu, label, why: "no time has passed since the last sample", source: source)); return
                }
                let share = Double(busy) / Double(total)
                out.append(Reading(id, .cpu, label, ReadingFormat.percent(share), raw: "\(busy) busy of \(total) ticks",
                                   source: source, kind: .calculated,
                                   note: "Busy ticks divided by all ticks since the last sample. 100% means every core was busy.",
                                   fraction: share))
            }
            add("cpu", "CPU in use", nil)
            if clusters.count > 1 {
                if let p = clusters["P"] { add("cpu.p", "Performance cores", p) }
                if let e = clusters["E"] { add("cpu.e", "Efficiency cores", e) }
            }
            previous = now
        } else {
            out.append(.missing("cpu", .cpu, "CPU in use", why: "the kernel returned no counters", source: source))
        }

        var load = [Double](repeating: 0, count: 3)
        if getloadavg(&load, 3) == 3 {
            out.append(Reading("load", .cpu, "Load average", load.map { String(format: "%.2f", $0) }.joined(separator: "  "),
                               raw: load.map { "\($0)" }.joined(separator: ", "), source: "getloadavg",
                               note: "Threads running or waiting, averaged over 1, 5 and 15 minutes."))
        }
        return out
    }

    // MARK: Memory

    private func memory() -> [Reading] {
        var out: [Reading] = []
        let source = "Mach host_statistics64"
        if let total = Kernel.integer("hw.memsize"), let vm = Kernel.memory() {
            let page = UInt64(vm_kernel_page_size)
            let app = UInt64(vm.internal_page_count) - min(UInt64(vm.purgeable_count), UInt64(vm.internal_page_count))
            let wired = UInt64(vm.wire_count), compressed = UInt64(vm.compressor_page_count)
            let used = (app + wired + compressed) * page
            out.append(Reading("memory", .memory, "Memory used", "\(ReadingFormat.gib(used)) of \(ReadingFormat.gib(total))",
                               raw: "(\(app) app + \(wired) wired + \(compressed) compressed) pages x \(page) bytes = \(used)",
                               source: source + ", sysctl hw.memsize", kind: .calculated,
                               note: "App, wired and compressed memory added together. Cached files are left out because macOS frees them on demand.",
                               fraction: Double(used) / Double(total)))
        } else {
            out.append(.missing("memory", .memory, "Memory used", why: "the kernel returned no statistics", source: source))
        }
        let key = "kern.memorystatus_vm_pressure_level"
        if let level = Kernel.integer(key) {
            let word = [1: "normal", 2: "warning", 4: "critical"][level] ?? "unknown level \(level)"
            out.append(Reading("pressure", .memory, "Memory pressure", word, raw: "\(level)", source: "sysctl \(key)",
                               note: "The kernel's own verdict: 1 normal, 2 warning, 4 critical."))
        }
        if let swap = Kernel.structure("vm.swapusage", xsw_usage()) {
            out.append(Reading("swap", .memory, "Swap used", ReadingFormat.gib(swap.xsu_used),
                               raw: "\(swap.xsu_used) of \(swap.xsu_total) bytes", source: "sysctl vm.swapusage"))
        }
        return out
    }

    // MARK: Battery

    private func battery() -> [Reading] {
        let source = "IOKit AppleSmartBattery"
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != 0 else {
            return [.missing("battery", .battery, "Battery", why: "this Mac reports no battery", source: source)]
        }
        defer { IOObjectRelease(service) }
        var properties: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(service, &properties, nil, 0) == KERN_SUCCESS,
              let all = properties?.takeRetainedValue() as? [String: Any] else {
            return [.missing("battery", .battery, "Battery", why: "IOKit returned no properties", source: source)]
        }
        // Recent macOS versions moved the capacity figures into a nested dictionary.
        let nested = all["BatteryData"] as? [String: Any] ?? [:]
        func integer(_ key: String) -> Int? {
            if let v = (all[key] as? NSNumber)?.intValue, v > 0 || nested[key] == nil { return v }
            return (nested[key] as? NSNumber)?.intValue
        }
        var out: [Reading] = []

        if let now = integer("CurrentCapacity"), let max = integer("MaxCapacity"), max > 0 {
            let state = all["IsCharging"] as? Bool == true ? "charging"
                : all["ExternalConnected"] as? Bool == true ? "plugged in" : "on battery"
            out.append(Reading("charge", .battery, "Charge", "\(now * 100 / max)%, \(state)",
                               raw: "CurrentCapacity \(now), MaxCapacity \(max)", source: source,
                               fraction: Double(now) / Double(max)))
        }
        out += slowReadings().filter { $0.group == .battery }
        if let design = integer("DesignCapacity"), design > 0 {
            for (id, key, label, note) in [
                ("health.raw", "AppleRawMaxCapacity", "Health, raw gauge", "The gauge's latest full-charge estimate. It can move by the minute, so watch the trend, not one reading."),
                ("health.nominal", "NominalChargeCapacity", "Health, nominal", "A second full-charge figure from the gauge. Apple does not document how it differs from the raw one."),
            ] {
                if let full = integer(key), full > 0 {
                    let share = Double(full) / Double(design)
                    out.append(Reading(id, .battery, label, "\(ReadingFormat.percent(share)), \(full) of \(design) mAh",
                                       raw: "\(key) \(full), DesignCapacity \(design)", source: source,
                                       kind: .calculated, note: note, fraction: share))
                } else {
                    out.append(.missing(id, .battery, label, why: "\(key) is missing", source: source))
                }
            }
        }
        if let cycles = integer("CycleCount") {
            out.append(Reading("cycles", .battery, "Charge cycles", "\(cycles)", raw: "CycleCount \(cycles)", source: source))
        }
        if let mV = integer("Voltage"), let mA = integer("InstantAmperage") ?? integer("Amperage") {
            let watts = Double(mV) * Double(mA) / 1_000_000
            out.append(Reading("flow", .battery, "Battery flow", String(format: "%+.2f W", watts),
                               raw: "\(mV) mV x \(mA) mA", source: source, kind: .calculated,
                               note: "Voltage times current. Negative means the battery is draining."))
        }
        return out
    }

    // MARK: Storage

    private func storage() -> [Reading] {
        var out: [Reading] = []
        let url = URL(fileURLWithPath: "/System/Volumes/Data")
        var fs = statfs()
        if statfs(url.path, &fs) == 0 {
            let block = UInt64(fs.f_bsize), total = UInt64(fs.f_blocks) * block, free = UInt64(fs.f_bavail) * block
            out.append(Reading("disk", .storage, "Disk free", "\(ReadingFormat.gb(free)) of \(ReadingFormat.gb(total))",
                               raw: "\(free) of \(total) bytes", source: "statfs /System/Volumes/Data",
                               note: "Space free right now. Finder can show more because it counts files macOS could clear.",
                               fraction: total > 0 ? 1 - Double(free) / Double(total) : nil))
        }
        return out + slowReadings().filter { $0.group == .storage }
    }

    /// Things that change over days. Read once a minute at most.
    private func slowReadings() -> [Reading] {
        if let slow, Date().timeIntervalSince(slow.at) < 60 { return slow.readings }
        let readings = [appleBatteryHealth()] + smart()
        slow = (Date(), readings)
        return readings
    }

    private func appleBatteryHealth() -> Reading {
        let source = "system_profiler SPPowerDataType"
        guard let data = Shell.run("/usr/sbin/system_profiler", ["SPPowerDataType", "-json"]),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let items = json["SPPowerDataType"] as? [[String: Any]],
              let health = items.compactMap({ $0["sppower_battery_health_info"] as? [String: Any] }).first,
              let maximum = health["sppower_battery_health_maximum_capacity"] as? String else {
            return .missing("health.apple", .battery, "Health, per macOS", why: "system_profiler gave no figure", source: source)
        }
        return Reading("health.apple", .battery, "Health, per macOS", maximum, raw: maximum, source: source,
                       note: "The figure in System Settings. Apple does not publish how it is worked out.",
                       fraction: Double(maximum.replacingOccurrences(of: "%", with: "")).map { $0 / 100 })
    }

    private func smart() -> [Reading] {
        let source = "NVMe SMART log, page 02h"
        switch SmartLog.read() {
        case .failure(let error):
            return [.missing("ssd", .storage, "SSD wear", why: error.text, source: source)]
        case .success(let log):
            let written = log.unitsWritten.multipliedReportingOverflow(by: 512_000)
            return [
                Reading("ssd.wear", .storage, "SSD wear", "\(log.percentUsed)% used", raw: "Percentage Used \(log.percentUsed)",
                        source: source, note: "The drive's estimate of rated life used. It can pass 100%.",
                        fraction: Double(log.percentUsed) / 100),
                Reading("ssd.spare", .storage, "SSD spare", "\(log.spare)%",
                        raw: "Available Spare \(log.spare), Critical Warning \(log.criticalWarning), Media Errors \(log.mediaErrors)", source: source),
                written.overflow
                    ? .missing("ssd.written", .storage, "SSD written", why: "\(log.unitsWritten) units is too large to convert", source: source)
                    : Reading("ssd.written", .storage, "SSD written", ReadingFormat.gb(written.partialValue),
                              raw: "\(log.unitsWritten) units x 512,000 bytes", source: source, kind: .calculated,
                              note: "The drive counts in units of 512,000 bytes, so this is that coarse."),
                Reading("ssd.temp", .storage, "SSD temperature", "\(Int(log.kelvin) - 273) °C", raw: "\(log.kelvin) K", source: source,
                        note: "The drive reports whole kelvins. Read once a minute."),
            ]
        }
    }

    // MARK: Heat and power

    private func heat() -> [Reading] {
        var out: [Reading] = []
        let state = ProcessInfo.processInfo.thermalState
        let word = switch state {
        case .nominal: "normal"; case .fair: "slightly raised"; case .serious: "high"; case .critical: "critical"
        @unknown default: "unknown"
        }
        out.append(Reading("thermal", .heat, "Thermal state", word, raw: "ProcessInfo.ThermalState \(state.rawValue)",
                           source: "ProcessInfo.thermalState", note: "macOS's own verdict, and the most dependable heat reading here."))

        guard let smc else {
            return out + [.missing("smc", .heat, "Sensors", why: "the SMC could not be opened", source: "SMC")]
        }
        func hottest(_ id: String, _ label: String, _ keys: [String], _ part: String) {
            // Unused sensors report zero or nonsense. Those are dropped, not averaged in.
            let values = keys.compactMap { key in smc.number(key).map { (key: key, value: $0) } }
                .filter { $0.value > 0 && $0.value < 130 }
            guard let top = values.max(by: { $0.value < $1.value }) else {
                out.append(.missing(id, .heat, label, why: "no matching sensor answered", source: "SMC")); return
            }
            out.append(Reading(id, .heat, label, String(format: "%.1f °C", top.value),
                               raw: "\(top.key) = \(top.value); hottest of \(values.count) sensors", source: "SMC key \(top.key)",
                               note: "The value is what the sensor reports. That it belongs to the \(part) is inferred from the key name, which Apple does not document."))
        }
        hottest("temp.cpu", "CPU, hottest", cpuKeys, "CPU")
        hottest("temp.gpu", "GPU, hottest", gpuKeys, "GPU")
        if !batteryKeys.isEmpty { hottest("temp.battery", "Battery, hottest", batteryKeys, "battery") }

        if let fans = smc.number("FNum") {
            if fans == 0 {
                out.append(Reading("fan", .heat, "Fan", "none fitted", raw: "FNum 0", source: "SMC key FNum"))
            }
            for i in 0..<Int(fans) {
                let label = fans > 1 ? "Fan \(i + 1)" : "Fan", key = "F\(i)Ac"
                guard let rpm = smc.number(key) else {
                    out.append(.missing("fan.\(i)", .heat, label, why: "no reply", source: "SMC key \(key)")); continue
                }
                let top = smc.number("F\(i)Mx")
                out.append(Reading("fan.\(i)", .heat, label, rpm == 0 ? "off" : String(format: "%.0f rpm", rpm),
                                   raw: "\(key) \(rpm), maximum \(top.map { "\($0)" } ?? "unknown")", source: "SMC key \(key)",
                                   note: rpm == 0 ? "Apple silicon laptops stop the fan when cool. This is normal." : nil,
                                   fraction: top.flatMap { $0 > 0 ? rpm / $0 : nil }))
            }
        }
        if let watts = smc.number("PSTR") {
            out.append(Reading("power", .heat, "System power", String(format: "%.2f W", watts), raw: "PSTR \(watts)", source: "SMC key PSTR",
                               note: "Widely taken to be total system power. Apple does not document this key."))
        }
        return out
    }
}

public enum Shell {
    public static func run(_ path: String, _ arguments: [String]) -> Data? {
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return process.terminationStatus == 0 ? data : nil
    }
    public static func text(_ path: String, _ arguments: [String]) -> String? {
        run(path, arguments).map { String(decoding: $0, as: UTF8.self) }
    }
}
