import Foundation
import IOKit

/// Read-only client for the System Management Controller, the chip that owns the fan and
/// temperature sensors. Apple does not document the key names.
final class SMC {
    private struct Version { var a: UInt8 = 0, b: UInt8 = 0, c: UInt8 = 0, d: UInt8 = 0; var release: UInt16 = 0 }
    private struct Limits { var version: UInt16 = 0, length: UInt16 = 0; var cpu: UInt32 = 0, gpu: UInt32 = 0, memory: UInt32 = 0 }
    private struct KeyInfo { var size: UInt32 = 0, type: UInt32 = 0; var attributes: UInt8 = 0 }
    private struct Message {
        var key: UInt32 = 0
        var version = Version()
        var limits = Limits()
        var info = KeyInfo()
        var padding: UInt16 = 0
        var result: UInt8 = 0, status: UInt8 = 0, command: UInt8 = 0
        var index: UInt32 = 0
        var bytes: (UInt64, UInt64, UInt64, UInt64) = (0, 0, 0, 0)
    }
    private enum Command { static let read: UInt8 = 5, keyAtIndex: UInt8 = 8, keyInfo: UInt8 = 9 }

    private var connection: io_connect_t = 0
    private var known: [UInt32: KeyInfo] = [:]

    init?() {
        // The controller expects exactly 80 bytes; anything else means the layout is wrong.
        guard MemoryLayout<Message>.stride == 80 else { return nil }
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        guard IOServiceOpen(service, mach_task_self_, 0, &connection) == kIOReturnSuccess else { return nil }
    }
    deinit { if connection != 0 { IOServiceClose(connection) } }

    private func send(_ message: Message) -> Message? {
        var input = message, output = Message()
        var size = MemoryLayout<Message>.stride
        let status = IOConnectCallStructMethod(connection, 2, &input, size, &output, &size)
        return status == kIOReturnSuccess && output.result == 0 ? output : nil
    }

    static func code(_ name: String) -> UInt32 { name.utf8.reduce(0) { $0 << 8 | UInt32($1) } }
    static func name(_ code: UInt32) -> String {
        String(decoding: [24, 16, 8, 0].map { UInt8(truncatingIfNeeded: code >> $0) }, as: UTF8.self)
    }

    private func bytes(_ key: UInt32) -> (type: String, data: [UInt8])? {
        if known[key] == nil {
            var ask = Message(); ask.key = key; ask.command = Command.keyInfo
            known[key] = send(ask)?.info
        }
        guard let info = known[key], info.size <= 32 else { return nil }
        var ask = Message(); ask.key = key; ask.command = Command.read; ask.info.size = info.size
        guard let reply = send(ask) else { return nil }
        return (Self.name(info.type), withUnsafeBytes(of: reply.bytes) { Array($0.prefix(Int(info.size))) })
    }

    /// Decodes only the types Yarrow uses. Unknown types return nil instead of a guess.
    func number(_ name: String) -> Double? {
        guard let (type, data) = bytes(Self.code(name)) else { return nil }
        switch type {
        case "flt " where data.count == 4:
            let value = Float(bitPattern: data.reversed().reduce(0) { $0 << 8 | UInt32($1) })
            return value.isFinite ? Double(value) : nil
        case "ui8 ", "ui16", "ui32": return Double(data.reduce(UInt64(0)) { $0 << 8 | UInt64($1) })
        default: return nil
        }
    }

    /// Every key on this Mac that starts with one of the prefixes.
    func keys(prefixes: [String]) -> [String] {
        guard let count = number("#KEY") else { return [] }
        return (0..<UInt32(count)).compactMap { index in
            var ask = Message(); ask.command = Command.keyAtIndex; ask.index = index
            guard let reply = send(ask) else { return nil }
            let name = Self.name(reply.key)
            return prefixes.contains(where: name.hasPrefix) ? name : nil
        }
    }
}
