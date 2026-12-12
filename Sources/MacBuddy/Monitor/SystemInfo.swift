import Foundation
import IOKit
import IOKit.ps

/// Facts about the machine that rarely change, plus cheap readings that the menu bar shows.
enum SystemInfo {
    static let modelName: String = {
        let entry = IORegistryEntryFromPath(kIOMainPortDefault, "IODeviceTree:/product")
        defer { IOObjectRelease(entry) }
        if entry != 0, let data = IORegistryEntryCreateCFProperty(entry, "product-name" as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue() as? Data {
            let s = String(decoding: data, as: UTF8.self).trimmingCharacters(in: CharacterSet(charactersIn: "\0"))
            if !s.isEmpty { return s }
        }
        return sysctlString("hw.model") ?? "Mac"
    }()

    static let chip: String = sysctlString("machdep.cpu.brand_string") ?? "Apple silicon"

    static let cores: String = {
        let p = sysctlInt("hw.perflevel0.physicalcpu") ?? 0
        let e = sysctlInt("hw.perflevel1.physicalcpu") ?? 0
        return p + e > 0 ? "\(p) performance + \(e) efficiency cores" : "\(ProcessInfo.processInfo.activeProcessorCount) cores"
    }()

    static let macOS: String = {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        return "macOS \(v.majorVersion).\(v.minorVersion)" + (v.patchVersion > 0 ? ".\(v.patchVersion)" : "")
    }()

    static var uptime: String {
        var tv = timeval()
        var size = MemoryLayout<timeval>.size
        guard sysctlbyname("kern.boottime", &tv, &size, nil, 0) == 0 else { return "—" }
        let secs = Int(Date().timeIntervalSince1970) - tv.tv_sec
        let d = secs / 86_400, h = (secs % 86_400) / 3600, m = (secs % 3600) / 60
        return d > 0 ? "\(d)d \(h)h" : (h > 0 ? "\(h)h \(m)m" : "\(m)m")
    }

    struct Battery {
        let cycles: Int?
        let healthPercent: Int?
        let temperatureC: Double?
    }

    /// Battery wear and temperature from the smart battery controller (no permissions needed).
    static func battery() -> Battery? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        var props: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(service, &props, kCFAllocatorDefault, 0) == KERN_SUCCESS,
              let d = props?.takeRetainedValue() as? [String: Any] else { return nil }
        // Newer macOS versions nest the capacity numbers inside "BatteryData".
        let nested = d["BatteryData"] as? [String: Any] ?? [:]
        func int(_ k: String) -> Int? { (d[k] as? Int) ?? (nested[k] as? Int) }
        let cycles = int("CycleCount")
        let design = int("DesignCapacity")
        let maxCap = int("NominalChargeCapacity") ?? int("AppleRawMaxCapacity")
        var health: Int?
        if let design, design > 0, let maxCap { health = min(100, Int((Double(maxCap) / Double(design) * 100).rounded())) }
        let temp = (int("Temperature") ?? int("VirtualTemperature")).map { Double($0) / 100 }   // centi-°C
        return Battery(cycles: cycles, healthPercent: health, temperatureC: temp)
    }

    /// Total bytes in/out across physical network interfaces since boot.
    static func networkBytes() -> (rx: UInt64, tx: UInt64) {
        var rx: UInt64 = 0, tx: UInt64 = 0
        var addrs: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&addrs) == 0, let first = addrs else { return (0, 0) }
        defer { freeifaddrs(addrs) }
        var p: UnsafeMutablePointer<ifaddrs>? = first
        while let ifa = p {
            let name = String(cString: ifa.pointee.ifa_name)
            if ifa.pointee.ifa_addr?.pointee.sa_family == UInt8(AF_LINK), name.hasPrefix("en"),
               let data = ifa.pointee.ifa_data?.assumingMemoryBound(to: if_data.self) {
                rx += UInt64(data.pointee.ifi_ibytes)
                tx += UInt64(data.pointee.ifi_obytes)
            }
            p = ifa.pointee.ifa_next
        }
        return (rx, tx)
    }

    private static func sysctlString(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buf = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buf, &size, nil, 0) == 0 else { return nil }
        return String(cString: buf)
    }

    private static func sysctlInt(_ name: String) -> Int? {
        var v: Int32 = 0
        var size = MemoryLayout<Int32>.size
        return sysctlbyname(name, &v, &size, nil, 0) == 0 ? Int(v) : nil
    }
}
