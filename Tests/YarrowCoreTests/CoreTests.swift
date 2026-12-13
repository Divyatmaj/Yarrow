import CryptoKit
import Foundation
import Testing
@testable import YarrowCore

private func log(_ edit: (inout [UInt8]) -> Void) -> [UInt8] {
    var b = [UInt8](repeating: 0, count: 512)
    b[1] = 0x2C; b[2] = 0x01 // 300 K
    edit(&b)
    return b
}

@Test func smartFieldsComeFromTheSpecifiedOffsets() throws {
    let s = try #require(SmartLog(bytes: log { $0[3] = 99; $0[5] = 2; $0[48] = 0x10; $0[49] = 0x27; $0[128] = 7; $0[160] = 3 }))
    #expect(s.kelvin == 300 && s.spare == 99 && s.percentUsed == 2)
    #expect(s.unitsWritten == 10_000 && s.powerOnHours == 7 && s.mediaErrors == 3)
}

@Test func badSmartLogsAreRejected() {
    #expect(SmartLog(bytes: [UInt8](repeating: 0, count: 512)) == nil)
    #expect(SmartLog(bytes: [1, 2, 3]) == nil)
    #expect(SmartLog(bytes: log { $0[56] = 1 }) == nil) // counter past 64 bits
}

@Test func cpuShareSurvivesCounterWrap() {
    let old = [Kernel.Ticks(user: .max - 4, system: 0, idle: 100, nice: 0)]
    let new = [Kernel.Ticks(user: 5, system: 10, idle: 180, nice: 0)]
    let (busy, total) = Kernel.busy(from: old, to: new)
    #expect(busy == 20 && total == 100)
}

@Test func cpuShareCanBeLimitedToSomeCores() {
    let old = [Kernel.Ticks(user: 0, system: 0, idle: 0, nice: 0), Kernel.Ticks(user: 0, system: 0, idle: 0, nice: 0)]
    let new = [Kernel.Ticks(user: 50, system: 0, idle: 50, nice: 0), Kernel.Ticks(user: 0, system: 0, idle: 100, nice: 0)]
    #expect(Kernel.busy(from: old, to: new, cores: [0]).busy == 50)
    #expect(Kernel.busy(from: old, to: new, cores: [1]).busy == 0)
}

@Test func missingReadingsNeverCarryANumber() {
    let r = Reading.missing("x", .heat, "X", why: "no reply", source: "SMC")
    #expect(r.value == "not available" && r.kind == .unavailable && r.fraction == nil)
}

@Test func formatting() {
    #expect(ReadingFormat.duration(90_060) == "1d 1h 1m")
    #expect(ReadingFormat.duration(0) == "0m")
    #expect(ReadingFormat.gb(1_500_000_000_000) == "1.50 TB")
    #expect(ReadingFormat.gib(17_179_869_184) == "16.00 GB")
}


@Test func psTimesOfEveryShape() {
    #expect(SystemTools.seconds("0:01.50") == 1.5)
    #expect(SystemTools.seconds("12:34.00") == 754)
    #expect(SystemTools.seconds("2:00:01.00") == 7201)
    #expect(SystemTools.seconds("1-00:00:02.00") == 86_402)
    #expect(SystemTools.seconds("soon") == nil)
}

@Test func psRows() {
    let rows = SystemTools.parsePS("    1  20480   0:02.00\n  417 1024 10:00.00\nrubbish\n")
    #expect(rows.count == 2)
    #expect(rows[1] == .init(cpuNs: 2e9, residentBytes: 20_971_520))
}

@Test func topRows() {
    let rows = SystemTools.parseTop("Processes: 700 total\nPhysMem: 15G used\n\nPID   MEM\n417   509M+\n551   4512K \n9     2G-\n0     0B\n")
    #expect(rows == [417: 509 << 20, 551: 4512 << 10, 9: 2 << 30, 0: 0])
}

@Test func onlyHigherVersionsCountAsUpdates() {
    #expect(AppUpdate.isNewer("v0.2.0", than: "0.1.0") && AppUpdate.isNewer("0.10.0", than: "0.9.1") && AppUpdate.isNewer("1.0.1", than: "1.0"))
    #expect(!AppUpdate.isNewer("0.1.0", than: "0.1.0") && !AppUpdate.isNewer("1.0", than: "1.0.0") && !AppUpdate.isNewer("0.1.9", than: "0.2.0"))
    #expect(!AppUpdate.isNewer("v0.3.0-beta", than: "0.2.0") && !AppUpdate.isNewer("", than: "0.2.0"))
}

@Test func onlyFilesSignedWithTheRightKeyAreTrusted() throws {
    let ours = Curve25519.Signing.PrivateKey(), theirs = Curve25519.Signing.PrivateKey(), file = Data("app".utf8)
    let key = ours.publicKey.rawRepresentation.base64EncodedString()
    let good = Data(try ours.signature(for: file).base64EncodedString().utf8)
    #expect(AppUpdate.isAuthentic(file, signature: good, key: key))
    #expect(!AppUpdate.isAuthentic(Data("apq".utf8), signature: good, key: key))
    #expect(!AppUpdate.isAuthentic(file, signature: Data(try theirs.signature(for: file).base64EncodedString().utf8), key: key))
    #expect(!AppUpdate.isAuthentic(file, signature: Data(), key: key))
}

@Test func impossibleCounterReadingsAreIgnored() {
    #expect(Counter.growth(from: 100, to: 350) == 250 && Counter.growth(from: 7, to: 7) == 0)
    let belowZero = UInt64(bitPattern: -4096)
    #expect(Counter.growth(from: 100, to: belowZero) == nil)
    #expect(Counter.growth(from: belowZero, to: 100) == nil)
    #expect(Counter.growth(from: 350, to: 100) == nil)
}
