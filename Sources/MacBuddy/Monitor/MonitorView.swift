import SwiftUI
import Charts

extension ProcessInfo.ThermalState {
    var label: String {
        switch self {
        case .nominal: "Normal"
        case .fair: "Warm"
        case .serious: "Hot"
        case .critical: "Very hot"
        @unknown default: "Unknown"
        }
    }
    var color: Color {
        switch self {
        case .nominal: .green
        case .fair: .yellow
        case .serious: .orange
        case .critical: .red
        @unknown default: .gray
        }
    }
}

struct MonitorView: View {
    @Environment(MonitorModel.self) private var monitor
    @Environment(AppStore.self) private var store
    @ViewState private var diagnosis: MonitorModel.Diagnosis?
    @ViewState private var openIncident: Incident.ID?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                SectionHeader(title: "Health & Heat",
                              subtitle: "Live load, and a plain-English record of every time your Mac got hot, froze or slowed down — with the cause.")
                if let s = monitor.latest {
                    stats(s)
                    cpuChart
                    diagnoseCard
                    topApps(s)
                } else {
                    ProgressView("Taking the first measurements…").frame(maxWidth: .infinity).padding(40)
                }
                incidentsSection
            }
            .padding(24)
        }
        .onAppear { if store.autoDiagnose { store.autoDiagnose = false; diagnosis = monitor.diagnoseNow() } }
        .onChange(of: store.autoDiagnose) { if store.autoDiagnose { store.autoDiagnose = false; diagnosis = monitor.diagnoseNow() } }
    }

    private func stats(_ s: Snapshot) -> some View {
        HStack(spacing: 12) {
            StatTile(title: "CPU", value: Format.percent(s.cpuTotal), caption: "\(ProcessInfo.processInfo.activeProcessorCount) cores", tint: s.cpuTotal > 75 ? .orange : .accentColor)
            StatTile(title: "Memory", value: Format.bytes(s.memUsed),
                     caption: "of \(Format.bytes(s.memTotal))" + (s.swapUsed > 0 ? " · \(Format.bytes(s.swapUsed)) swap" : ""),
                     tint: s.memPressure >= 2 ? .orange : .accentColor)
            StatTile(title: "Temperature", value: s.thermal.label, caption: s.thermal == .nominal ? "No throttling" : "macOS is managing heat", tint: s.thermal.color)
            StatTile(title: "Power", value: s.batteryPercent.map { "\($0)%" } ?? "AC",
                     caption: s.charging ? "Charging" : (s.onBattery ? "On battery" : "Plugged in"))
            StatTile(title: "Mac Buddy itself", value: Format.percent(s.selfCPU, digits: 1),
                     caption: Format.bytes(s.selfMemory) + " memory", tint: .secondary)
        }
    }

    private var cpuChart: some View {
        Card {
            VStack(alignment: .leading, spacing: 8) {
                Text("CPU — last 10 minutes").font(.headline)
                Chart(monitor.history, id: \.date) { s in
                    AreaMark(x: .value("Time", s.date), y: .value("CPU", s.cpuTotal))
                        .foregroundStyle(Color.accentColor.opacity(0.25).gradient)
                    LineMark(x: .value("Time", s.date), y: .value("CPU", s.cpuTotal))
                        .foregroundStyle(Color.accentColor)
                }
                .chartYScale(domain: 0...100)
                .chartYAxis { AxisMarks(values: [0, 50, 100]) { v in AxisGridLine(); AxisValueLabel { Text("\(v.as(Int.self) ?? 0)%") } } }
                .frame(height: 120)
            }
        }
    }

    private var diagnoseCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Why is my Mac slow or warm right now?").font(.headline)
                    Spacer()
                    Button(diagnosis == nil ? "Diagnose" : "Diagnose again") { diagnosis = monitor.diagnoseNow() }
                        .buttonStyle(.borderedProminent)
                }
                if let d = diagnosis {
                    Text(d.headline)
                    ForEach(d.culprits) { CulpritRow(culprit: $0) }
                    ForEach(d.notes, id: \.self) { Label($0, systemImage: "lightbulb").font(.callout).foregroundStyle(.secondary) }
                }
            }
        }
    }

    private func topApps(_ s: Snapshot) -> some View {
        Card {
            VStack(alignment: .leading, spacing: 8) {
                Text("Busiest apps right now").font(.headline)
                let maxCPU = max(100, s.apps.first?.cpu ?? 100)
                ForEach(s.apps.prefix(8)) { a in
                    let info = ProcessCatalog.explain(group: a.group, names: a.sampleNames)
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(a.group).font(.callout.weight(.medium))
                            Text(info.what).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        .frame(width: 320, alignment: .leading)
                        ShareBar(fraction: a.cpu / maxCPU, tint: a.cpu > 100 ? .orange : .accentColor)
                        Text(Format.percent(a.cpu)).font(.callout.monospacedDigit()).frame(width: 60, alignment: .trailing)
                        Text(Format.bytes(a.memory)).font(.caption.monospacedDigit()).foregroundStyle(.secondary).frame(width: 70, alignment: .trailing)
                    }
                    .help(info.advice)
                }
            }
        }
    }

    private var incidentsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("What happened").font(.title2.weight(.semibold))
                Spacer()
                if !monitor.incidents.isEmpty { Button("Clear history") { monitor.clearIncidents() }.buttonStyle(.link) }
            }
            if monitor.incidents.isEmpty {
                Text("No heat, freezes or overloads recorded yet. Mac Buddy keeps watching quietly in the menu bar and will explain anything that happens.")
                    .foregroundStyle(.secondary)
            }
            ForEach(monitor.incidents) { inc in
                IncidentCard(incident: inc, expanded: openIncident == inc.id) {
                    openIncident = openIncident == inc.id ? nil : inc.id
                }
            }
        }
    }
}

struct CulpritRow: View {
    let culprit: Culprit
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(culprit.name).font(.callout.weight(.semibold))
                Spacer()
                if culprit.cpu > 0 { Text("\(Int(culprit.cpu))% CPU").font(.caption.monospacedDigit()) }
                if culprit.memory > 0 { Text(Format.bytes(culprit.memory)).font(.caption.monospacedDigit()).foregroundStyle(.secondary) }
                if culprit.writes > 100_000_000 { Text("wrote \(Format.bytes(culprit.writes))").font(.caption).foregroundStyle(.secondary) }
            }
            Text(culprit.what).font(.caption).foregroundStyle(.secondary)
            Label(culprit.advice, systemImage: "arrow.turn.down.right").font(.caption)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.04)))
    }
}

struct IncidentCard: View {
    let incident: Incident
    let expanded: Bool
    let toggle: () -> Void
    var tint: Color { incident.kind.severity >= 3 ? .red : (incident.kind.severity == 2 ? .orange : .yellow) }

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 8) {
                Button(action: toggle) {
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: incident.kind.icon).font(.title2).foregroundStyle(tint).frame(width: 28)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(incident.title).font(.headline)
                            Text(incident.summary).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.leading)
                        }
                        Spacer()
                        VStack(alignment: .trailing) {
                            Text(Format.time(incident.date)).font(.caption).foregroundStyle(.secondary)
                            Image(systemName: expanded ? "chevron.up" : "chevron.down").foregroundStyle(.tertiary)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if expanded {
                    ForEach(incident.culprits) { CulpritRow(culprit: $0) }
                    ForEach(incident.context, id: \.self) { Label($0, systemImage: "lightbulb").font(.callout).foregroundStyle(.secondary) }
                }
            }
        }
    }
}
