import CNVMe
import Foundation

/// Fields from the NVMe SMART / Health log, at the offsets the NVMe specification gives.
public struct SmartLog: Sendable {
    public let criticalWarning: UInt8
    public let kelvin: UInt16
    public let spare: UInt8
    public let percentUsed: UInt8
    public let unitsRead, unitsWritten, powerOnHours, mediaErrors: UInt64

    public init?(bytes b: [UInt8]) {
        guard b.count >= 512 else { return nil }
        // These are 128-bit counters. A value past 64 bits is rejected, not truncated.
        func counter(_ at: Int) -> UInt64? {
            guard b[(at + 8)..<(at + 16)].allSatisfy({ $0 == 0 }) else { return nil }
            return b[at..<(at + 8)].reversed().reduce(0) { $0 << 8 | UInt64($1) }
        }
        guard let read = counter(32), let written = counter(48),
              let hours = counter(128), let errors = counter(160) else { return nil }
        criticalWarning = b[0]
        kelvin = UInt16(b[1]) | UInt16(b[2]) << 8
        spare = b[3]
        percentUsed = b[5]
        unitsRead = read; unitsWritten = written; powerOnHours = hours; mediaErrors = errors
        guard kelvin > 0 else { return nil } // an all-zero log is a failed read
    }

    public static func read() -> Result<SmartLog, SmartError> {
        var buffer = [UInt8](repeating: 0, count: 512)
        let code = yarrow_read_nvme_smart(&buffer)
        guard code == 0 else { return .failure(SmartError(text: String(format: "IOKit error 0x%08x", UInt32(bitPattern: code)))) }
        guard let log = SmartLog(bytes: buffer) else { return .failure(SmartError(text: "the drive returned a log Yarrow could not decode")) }
        return .success(log)
    }
}
public struct SmartError: Error, Sendable { public let text: String }
