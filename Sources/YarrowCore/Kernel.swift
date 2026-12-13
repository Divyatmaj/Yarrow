import Foundation

/// sysctl and Mach calls: the same kernel counters top and Activity Monitor start from.
public enum Kernel {
    public static func string(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return nil }
        return String(decoding: buffer.prefix(while: { $0 != 0 }), as: UTF8.self)
    }

    public static func integer(_ name: String) -> UInt64? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0 else { return nil }
        if size == 4 {
            var v: UInt32 = 0
            return sysctlbyname(name, &v, &size, nil, 0) == 0 ? UInt64(v) : nil
        }
        guard size == 8 else { return nil }
        var v: UInt64 = 0
        return sysctlbyname(name, &v, &size, nil, 0) == 0 ? v : nil
    }

    static func structure<T: BitwiseCopyable>(_ name: String, _ initial: T) -> T? {
        var value = initial
        var size = MemoryLayout<T>.size
        return sysctlbyname(name, &value, &size, nil, 0) == 0 ? value : nil
    }

    public struct Ticks: Equatable, Sendable {
        public var user: UInt32, system: UInt32, idle: UInt32, nice: UInt32
        public init(user: UInt32, system: UInt32, idle: UInt32, nice: UInt32) {
            self.user = user; self.system = system; self.idle = idle; self.nice = nice
        }
    }

    private static let host = mach_host_self()

    public static func cpuTicks() -> [Ticks]? {
        var count: natural_t = 0, infoCount: mach_msg_type_number_t = 0
        var info: processor_info_array_t?
        guard host_processor_info(host, PROCESSOR_CPU_LOAD_INFO, &count, &info, &infoCount) == KERN_SUCCESS,
              let info else { return nil }
        defer {
            vm_deallocate(mach_task_self_, vm_address_t(UInt(bitPattern: info)),
                          vm_size_t(Int(infoCount) * MemoryLayout<integer_t>.stride))
        }
        return (0..<Int(count)).map { cpu in
            func tick(_ state: Int32) -> UInt32 { UInt32(bitPattern: info[cpu * Int(CPU_STATE_MAX) + Int(state)]) }
            return Ticks(user: tick(CPU_STATE_USER), system: tick(CPU_STATE_SYSTEM),
                         idle: tick(CPU_STATE_IDLE), nice: tick(CPU_STATE_NICE))
        }
    }

    /// Busy and total ticks between two samples. Counters are 32-bit and wrap, hence &-.
    public static func busy(from old: [Ticks], to new: [Ticks], cores: [Int]? = nil) -> (busy: UInt64, total: UInt64) {
        var busy: UInt64 = 0, total: UInt64 = 0
        for i in cores ?? Array(new.indices) where i < old.count && i < new.count {
            let active = UInt64(new[i].user &- old[i].user) + UInt64(new[i].system &- old[i].system)
                + UInt64(new[i].nice &- old[i].nice)
            busy += active
            total += active + UInt64(new[i].idle &- old[i].idle)
        }
        return (busy, total)
    }

    public static func memory() -> vm_statistics64? {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        return result == KERN_SUCCESS ? stats : nil
    }
}
