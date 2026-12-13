import SwiftUI
import YarrowCore

@MainActor @Observable
final class HardwareModel {
    private(set) var readings: [Reading] = []
    private(set) var isLoading = false
    var open: Set<String> = []

    @ObservationIgnored private let queue = DispatchQueue(label: "hardware.probe", qos: .utility)
    @ObservationIgnored private var probe: Probe?   // touched only on `queue`
    @ObservationIgnored private var timer: Timer?

    func start() {
        timer?.invalidate()
        let t = Timer(timeInterval: 3, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard NSApp.windows.contains(where: { isMainWindow($0) && $0.occlusionState.contains(.visible) }) else { return }
                self?.reload()
            }
        }
        t.tolerance = 0.3
        RunLoop.main.add(t, forMode: .common)
        timer = t
        reload()
    }

    func stop() { timer?.invalidate(); timer = nil }

    func reload() {
        guard !isLoading else { return }
        isLoading = true
        queue.async { [self] in
            if probe == nil { probe = Probe(); Thread.sleep(forTimeInterval: 0.5) }
            let found = probe?.read() ?? []
            DispatchQueue.main.async { self.readings = found; self.isLoading = false }
        }
    }
}

/// Every hardware reading with its raw value and where it came from.
struct HardwareView: View {
    @Environment(HardwareModel.self) private var model

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(alignment: .top) {
                    SectionHeader(title: "Hardware", subtitle: "What the sensors, battery and SSD report. Click a line for its raw value and source. Anything unreadable says so; nothing is guessed.")
                    Button { model.reload() } label: { Label("Reload", systemImage: "arrow.clockwise") }
                        .keyboardShortcut("r").disabled(model.isLoading)
                }
                if model.readings.isEmpty {
                    ProgressView("Taking the first readings…").frame(maxWidth: .infinity).padding(40)
                } else {
                    HStack(alignment: .top, spacing: 12) {
                        VStack(spacing: 12) { ForEach([Reading.Group.battery, .storage], id: \.self, content: card) }
                        VStack(spacing: 12) { ForEach([Reading.Group.heat, .cpu, .memory, .system], id: \.self, content: card) }
                    }
                }
            }
            .padding(24)
        }
        .onAppear { model.start() }
        .onDisappear { model.stop() }
    }

    private func card(_ group: Reading.Group) -> some View {
        Card {
            VStack(alignment: .leading, spacing: 0) {
                Text(group.rawValue).font(.headline).padding(.bottom, 6)
                ForEach(model.readings.filter { $0.group == group }) { row($0) }
            }
        }
    }

    private func row(_ r: Reading) -> some View {
        let isOpen = model.open.contains(r.id)
        return VStack(alignment: .leading, spacing: 0) {
            Button {
                if model.open.remove(r.id) == nil { model.open.insert(r.id) }
            } label: {
                HStack {
                    Text(r.label).foregroundStyle(.secondary)
                    Spacer()
                    Text(r.value).monospacedDigit().foregroundStyle(r.kind == .unavailable ? .secondary : .primary)
                }
                .padding(.vertical, 4).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(isOpen ? "Hides where this came from" : "Shows where this came from")
            if isOpen {
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(r.kind == .unavailable ? "Why" : "Raw"): \(r.raw)")
                    Text("Source: \(r.source), \(r.kind.rawValue)")
                    Text("Read at \(r.readAt.formatted(date: .omitted, time: .standard))")
                    if let note = r.note { Text(note).foregroundStyle(.secondary).padding(.top, 2) }
                }
                .font(.caption).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                .padding(8).frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.05)))
                .padding(.vertical, 3)
            }
        }
    }
}
