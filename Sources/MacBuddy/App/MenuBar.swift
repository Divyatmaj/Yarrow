import SwiftUI

struct MenuBarLabel: View {
    @Environment(MonitorModel.self) private var monitor
    var body: some View {
        let t = monitor.latest?.thermal ?? .nominal
        let icon = switch t {
        case .nominal: "gauge.with.dots.needle.33percent"
        case .fair: "gauge.with.dots.needle.50percent"
        default: "flame.fill"
        }
        Image(systemName: icon)
    }
}

struct MenuBarPanel: View {
    @Environment(MonitorModel.self) private var monitor
    @Environment(AppStore.self) private var store
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Mac Buddy").font(.headline)
                Spacer()
                if let s = monitor.latest {
                    Label(s.thermal.label, systemImage: "thermometer.medium").foregroundStyle(s.thermal.color).font(.callout)
                }
            }
            if let s = monitor.latest {
                let disk = DiskInfo.current()
                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 6) {
                    GridRow { Text("CPU").foregroundStyle(.secondary); ShareBar(fraction: s.cpuTotal / 100); Text(Format.percent(s.cpuTotal)).monospacedDigit() }
                    GridRow { Text("Memory").foregroundStyle(.secondary); ShareBar(fraction: Double(s.memUsed) / Double(max(1, s.memTotal)), tint: s.memPressure >= 2 ? .orange : .accentColor); Text(Format.bytes(s.memUsed)).monospacedDigit() }
                    GridRow { Text("Disk").foregroundStyle(.secondary); ShareBar(fraction: Double(disk.used) / Double(max(1, disk.total))); Text(Format.bytes(disk.available) + " free").monospacedDigit() }
                }
                .font(.callout)
                Divider()
                Text("Busiest apps").font(.caption).foregroundStyle(.secondary)
                ForEach(s.apps.prefix(4)) { a in
                    HStack {
                        Text(a.group).lineLimit(1)
                        Spacer()
                        Text(Format.percent(a.cpu)).monospacedDigit().foregroundStyle(a.cpu > 100 ? .orange : .secondary)
                    }
                    .font(.callout)
                    .help(ProcessCatalog.explain(group: a.group, names: a.sampleNames).what)
                }
                if let inc = monitor.incidents.first, Date().timeIntervalSince(inc.date) < 6 * 3600 {
                    Divider()
                    Label(inc.title, systemImage: inc.kind.icon).font(.callout.weight(.medium))
                    Text(inc.summary).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Text("Mac Buddy is using \(Format.percent(s.selfCPU, digits: 1)) CPU").font(.caption2).foregroundStyle(.tertiary)
            } else {
                ProgressView().frame(maxWidth: .infinity)
            }
            Divider()
            HStack {
                Button("Open Mac Buddy") {
                    openWindow(id: "main")
                    NSApp.activate()
                }
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
            }
        }
        .padding(14)
        .frame(width: 300)
    }
}
