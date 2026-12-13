import Foundation

/// `MacBuddy --selftest` exercises the engines without any UI and prints what they find.
/// Nothing is deleted.
enum SelfTest {
    static func runIfRequested() {
        guard CommandLine.arguments.contains("--selftest") else { return }
        let start = Date()
        print("== Sampler ==")
        let sampler = SystemSampler()
        let sem = DispatchSemaphore(value: 0)
        var snaps: [Snapshot] = []
        sampler.onSnapshot = { s in snaps.append(s); if snaps.count == 2 { sem.signal() } }
        sampler.start(interval: 2)
        _ = sem.wait(timeout: .now() + 15)
        sampler.stop()
        if let s = snaps.last {
            print(String(format: "CPU %.1f%%  mem %@ / %@  pressure %d  thermal %@  battery %@",
                         s.cpuTotal, Format.memory(s.memUsed), Format.memory(s.memTotal), s.memPressure,
                         "\(s.thermal.rawValue)", s.batteryPercent.map { "\($0)%" } ?? "n/a"))
            for a in s.apps.prefix(8) {
                print(String(format: "  %-40@ %6.1f%%  %@  (%d procs: %@)", a.group as NSString, a.cpu, Format.memory(a.memory), a.processCount, a.sampleNames.joined(separator: ", ")))
            }
            print(String(format: "  self: %.2f%% CPU, %@", s.selfCPU, Format.memory(s.selfMemory)))
        } else { print("  no samples!") }

        print("\n== Cleanup rules ==")
        let ctx = ScanContext(runningBundleIDs: [], token: CancelToken())
        var total: Int64 = 0
        for rule in JunkCatalog.rules {
            let t0 = Date()
            let urls = rule.resolve(ctx)
            let size = urls.reduce(Int64(0)) { $0 + DiskWalker.size(of: $1.path) }
            total += size
            print(String(format: "  %-34@ %4d items %10@  (%.1fs)", rule.title as NSString, urls.count, Format.bytes(size), Date().timeIntervalSince(t0)))
        }
        print("  total (may overlap): \(Format.bytes(total))")

        print("\n== Insights ==")
        for i in Insights.gather() { print("  • \(i.title)\n    \(i.detail)") }
        print(String(format: "\nDone in %.1fs", Date().timeIntervalSince(start)))
        exit(0)
    }
}
