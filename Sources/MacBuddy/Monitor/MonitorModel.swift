import AppKit
import Observation
import UserNotifications

/// Keeps a rolling window of samples, detects when something goes wrong
/// (heat, stalls, runaway apps, memory or disk pressure) and explains the cause.
@MainActor @Observable
final class MonitorModel {
    private(set) var latest: Snapshot?
    private(set) var history: [Snapshot] = []          // ~10 minutes
    private(set) var incidents: [Incident] = IncidentStore.load()

    private let sampler = SystemSampler()
    private var lastFired: [Incident.Kind: Date] = [:]
    private var thermalSince: (state: ProcessInfo.ThermalState, date: Date)?
    private var asleep = false
    private var lastSampleDate: Date?
    private var observers: [NSObjectProtocol] = []

    var historyCapacity: Int { max(60, Int(600 / Prefs.sampleInterval)) }

    func start() {
        sampler.onSnapshot = { [weak self] snap in
            Task { @MainActor in self?.ingest(snap) }
        }
        sampler.start(interval: Prefs.sampleInterval)
        let ws = NSWorkspace.shared.notificationCenter
        observers.append(ws.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.asleep = true }
        })
        observers.append(ws.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.asleep = false; self?.lastSampleDate = nil }
        })
        Notifier.requestPermission()
    }

    func restartSampler() { sampler.start(interval: Prefs.sampleInterval) }

    func clearIncidents() { incidents = []; IncidentStore.save([]) }

    // MARK: ingest

    private func ingest(_ s: Snapshot) {
        detectStall(s)
        latest = s
        lastSampleDate = s.date
        history.append(s)
        if history.count > historyCapacity { history.removeFirst(history.count - historyCapacity) }
        evaluate(s)
    }

    private func window(seconds: Double) -> [Snapshot] {
        let cutoff = Date().addingTimeInterval(-seconds)
        return history.filter { $0.date >= cutoff }
    }

    // MARK: detection rules

    private func detectStall(_ s: Snapshot) {
        // If our tiny timer fired far later than scheduled while the Mac was awake,
        // the whole system was starved — exactly the "won't take any input" freeze.
        guard !asleep, let last = lastSampleDate else { return }
        let gap = s.date.timeIntervalSince(last)
        let expected = Prefs.sampleInterval
        guard gap > max(20, expected * 4) else { return }
        let before = Array(history.suffix(6))
        var all = before; all.append(s)
        let culprits = topCulprits(in: all, limit: 4)
        var ctx = contextNotes(culprits: culprits, snapshots: all)
        ctx.insert("Yarrow expected to check in every \(Int(expected)) s but was blocked for \(Int(gap)) s.", at: 0)
        fire(.stall,
             title: "Your Mac froze for about \(Int(gap)) seconds",
             summary: culprits.first.map { "The system was overloaded — most likely by \($0.name)." } ?? "The system was overloaded.",
             culprits: culprits, context: ctx, cooldown: 120)
    }

    private func evaluate(_ s: Snapshot) {
        // Thermal state
        if thermalSince?.state != s.thermal { thermalSince = (s.thermal, s.date) }
        let thermalDuration = thermalSince.map { s.date.timeIntervalSince($0.date) } ?? 0
        if s.thermal == .serious || s.thermal == .critical {
            let w = window(seconds: 180)
            let culprits = topCulprits(in: w, limit: 4)
            fire(.hot,
                 title: s.thermal == .critical ? "Your Mac is critically hot" : "Your Mac is running hot",
                 summary: headline(for: culprits, fallback: "macOS is slowing the processor to cool down."),
                 culprits: culprits, context: contextNotes(culprits: culprits, snapshots: w), cooldown: 900)
        } else if s.thermal == .fair && thermalDuration > 240 {
            let w = window(seconds: 240)
            let culprits = topCulprits(in: w, limit: 3)
            fire(.warm, title: "Your Mac has been warm for a few minutes",
                 summary: headline(for: culprits, fallback: "Sustained load is warming it up."),
                 culprits: culprits, context: contextNotes(culprits: culprits, snapshots: w), cooldown: 1800, notify: false)
        }

        // Sustained heavy CPU (2 minutes over 75% of all cores)
        let w2 = window(seconds: 120)
        if w2.count >= 8, average(w2.map(\.cpuTotal)) > 75 {
            let culprits = topCulprits(in: w2, limit: 4)
            fire(.heavyLoad, title: "Your Mac has been working flat out for 2 minutes",
                 summary: headline(for: culprits, fallback: "Many apps are busy at once."),
                 culprits: culprits, context: contextNotes(culprits: culprits, snapshots: w2), cooldown: 1200)
        }

        // Runaway app: one app averaging > 1.5 cores for 5 minutes
        let w5 = window(seconds: 300)
        if w5.count >= 20 {
            let culprits = topCulprits(in: w5, limit: 3)
            if let top = culprits.first, top.cpu > 150 {
                fire(.runaway, title: "\(top.name) has been busy for 5+ minutes",
                     summary: "It has averaged \(Int(top.cpu))% CPU (about \(String(format: "%.1f", top.cpu / 100)) cores) the whole time.",
                     culprits: [top], context: contextNotes(culprits: [top], snapshots: w5), cooldown: 1800)
            }
        }

        // Memory pressure
        if s.memPressure >= 2 {
            let mem = s.apps.sorted { $0.memory > $1.memory }.prefix(4).map(culprit(from:))
            fire(.memory, title: s.memPressure >= 4 ? "Your Mac is out of memory" : "Memory is running low",
                 summary: "macOS is compressing memory and swapping to disk, which makes everything slower and warmer.",
                 culprits: Array(mem),
                 context: ["\(Format.memory(s.memUsed)) of \(Format.memory(s.memTotal)) in use, \(Format.memory(s.swapUsed)) swapped to disk."],
                 cooldown: 900)
        }

        // Heavy disk writing: an app writing > 3 GB in 5 minutes
        if w5.count >= 20 {
            var writes: [String: (Double, [String])] = [:]
            for snap in w5 { for a in snap.apps { writes[a.group, default: (0, a.sampleNames)].0 += a.writeRate * snap.interval } }
            if let (name, v) = writes.max(by: { $0.value.0 < $1.value.0 }), v.0 > 3e9 {
                let info = ProcessCatalog.explain(group: name, names: v.1)
                fire(.disk, title: "\(name) wrote \(Format.bytes(Format.wholeBytes(v.0))) to disk in 5 minutes",
                     summary: "Constant disk writing keeps the SSD and CPU busy and can trigger iCloud and Spotlight work too.",
                     culprits: [Culprit(name: name, cpu: 0, memory: 0, writes: Format.wholeBytes(v.0), what: info.what, advice: info.advice)],
                     context: [], cooldown: 1800, notify: false)
            }
        }
    }

    struct Diagnosis { let headline: String; let culprits: [Culprit]; let notes: [String] }

    /// Instant answer to "why is my Mac slow/hot right now?" from the last minute of samples.
    func diagnoseNow() -> Diagnosis {
        let w = window(seconds: 60)
        let culprits = topCulprits(in: w, limit: 5)
        let avg = average(w.map(\.cpuTotal))
        let calm = avg < 25 && (latest?.thermal ?? .nominal) == .nominal && (latest?.memPressure ?? 1) < 2
        let headline = calm
            ? "Everything looks calm — total CPU is around \(Int(avg))% and temperature is normal."
            : headline(for: culprits, fallback: "Load is spread across many small processes.")
        return Diagnosis(headline: headline, culprits: culprits, notes: calm ? [] : contextNotes(culprits: culprits, snapshots: w))
    }

    // MARK: attribution

    private func topCulprits(in snaps: [Snapshot], limit: Int) -> [Culprit] {
        guard !snaps.isEmpty else { return [] }
        var agg: [String: (cpu: Double, mem: Int64, writes: Double, names: [String])] = [:]
        for s in snaps {
            for a in s.apps {
                var e = agg[a.group] ?? (0, 0, 0, a.sampleNames)
                e.cpu += a.cpu
                e.mem = max(e.mem, a.memory)
                e.writes += a.writeRate * s.interval
                agg[a.group] = e
            }
        }
        let n = Double(snaps.count)
        return agg.map { (key: $0.key, cpu: $0.value.cpu / n, mem: $0.value.mem, writes: $0.value.writes, names: $0.value.names) }
            .filter { $0.cpu > 5 && $0.key != "Yarrow" }
            .sorted { $0.cpu > $1.cpu }
            .prefix(limit)
            .map { e in
                let info = ProcessCatalog.explain(group: e.key, names: e.names)
                return Culprit(name: e.key, cpu: e.cpu, memory: e.mem, writes: Format.wholeBytes(e.writes), what: info.what, advice: info.advice)
            }
    }

    private func culprit(from a: AppUsage) -> Culprit {
        let info = ProcessCatalog.explain(group: a.group, names: a.sampleNames)
        return Culprit(name: a.group, cpu: a.cpu, memory: a.memory, writes: 0, what: info.what, advice: info.advice)
    }

    private func headline(for culprits: [Culprit], fallback: String) -> String {
        guard let top = culprits.first else { return fallback }
        let share = top.cpu / Double(ProcessInfo.processInfo.activeProcessorCount)
        var s = "Mainly caused by \(top.name), using \(Int(top.cpu))% CPU (~\(Int(share))% of your whole processor)"
        if culprits.count > 1 { s += ", followed by \(culprits[1].name)" }
        return s + "."
    }

    /// Cross-checks culprits against each other and the machine's state to explain *why*.
    func contextNotes(culprits: [Culprit], snapshots: [Snapshot]) -> [String] {
        var notes: [String] = []
        let names = Set(culprits.map(\.name))
        let infos = culprits.map { ProcessCatalog.explain(group: $0.name, names: []) }
        let categories = Set(infos.map(\.category))
        let runningApps = Set(NSWorkspace.shared.runningApplications.compactMap(\.localizedName))
        let desktopInICloud = FileManager.default.fileExists(atPath: URL.home.sub("Library/Mobile Documents/com~apple~CloudDocs/Desktop").path)

        if categories.contains(.iCloud) && (runningApps.contains("Xcode") || names.contains("Xcode")) {
            notes.append("iCloud is syncing while Xcode is open. If your project lives on the Desktop or in Documents\(desktopInICloud ? " (which sync to iCloud on this Mac)" : ""), every build and index file gets uploaded — move the project to a folder outside iCloud.")
        } else if categories.contains(.iCloud) && desktopInICloud {
            notes.append("Your Desktop and Documents sync to iCloud, so big changes there (projects, downloads, node_modules) make iCloud work hard.")
        }
        if categories.contains(.spotlight) && categories.contains(.iCloud) {
            notes.append("Spotlight is re-indexing the same files iCloud is syncing — the two amplify each other.")
        }
        if names.contains("WindowServer (screen drawing)") || names.contains("WindowServer") {
            notes.append("Screen drawing was overloaded, which is why the cursor and keyboard can feel unresponsive.")
        }
        if names.contains(where: { $0.contains("kernel_task") }) {
            notes.append("macOS was actively throttling the CPU to shed heat.")
        }
        if let last = snapshots.last {
            if last.charging { notes.append("The Mac was charging, which adds battery heat on top of the CPU load.") }
            if last.memPressure >= 2 { notes.append("Memory was also tight (\(Format.memory(last.swapUsed)) swapped), adding disk work.") }
        }
        let avg = average(snapshots.map(\.cpuTotal))
        if avg > 0 { notes.append("Average total CPU during this period: \(Int(avg))%.") }
        return notes
    }

    // MARK: firing

    private func fire(_ kind: Incident.Kind, title: String, summary: String, culprits: [Culprit],
                      context: [String], cooldown: TimeInterval, notify: Bool = true) {
        if let last = lastFired[kind], Date().timeIntervalSince(last) < cooldown { return }
        lastFired[kind] = Date()
        let incident = Incident(date: Date(), kind: kind, title: title, summary: summary, culprits: culprits, context: context)
        incidents.insert(incident, at: 0)
        IncidentStore.save(incidents)
        if notify && Prefs.notificationsEnabled { Notifier.post(incident) }
    }

    private func average(_ v: [Double]) -> Double { v.isEmpty ? 0 : v.reduce(0, +) / Double(v.count) }
}

enum Notifier {
    /// UserNotifications needs a real app bundle; when run unbundled (swift run) we just skip it.
    static var available: Bool { Bundle.main.bundleIdentifier != nil && Bundle.main.bundlePath.hasSuffix(".app") }

    static func requestPermission() {
        guard available else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    static func post(_ incident: Incident) {
        guard available else { return }
        let content = UNMutableNotificationContent()
        content.title = incident.title
        var body = incident.summary
        if let tip = incident.culprits.first?.advice { body += " " + tip }
        content.body = body
        content.sound = incident.kind.severity >= 3 ? .default : nil
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: incident.id.uuidString, content: content, trigger: nil))
    }
}
