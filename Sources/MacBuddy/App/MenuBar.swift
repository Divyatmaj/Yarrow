import SwiftUI

struct MenuBarLabel: View {
    @Environment(MonitorModel.self) private var monitor
    @Environment(AppStore.self) private var store
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        let s = monitor.latest
        let icon = switch s?.thermal ?? .nominal {
        case .nominal: "gauge.with.dots.needle.33percent"
        case .fair: "gauge.with.dots.needle.50percent"
        default: "flame.fill"
        }
        Group {
            if store.showCPUInMenuBar, let s {
                Text("\(Image(systemName: icon)) \(Int(s.cpuTotal.rounded()))%").monospacedDigit()
            } else {
                Image(systemName: icon)
            }
        }
        .onAppear { store.openWindowAction = { openWindow(id: "main") } }
    }
}

struct MenuBarPanel: View {
    @Environment(MonitorModel.self) private var monitor
    @Environment(AppStore.self) private var store
    @ViewState private var battery = SystemInfo.battery()
    @ViewState private var disk = DiskInfo.current()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if let s = monitor.latest {
                gauges(s)
                Divider()
                busiest(s)
                if let inc = monitor.incidents.first, Date().timeIntervalSince(inc.date) < 6 * 3600 {
                    Divider()
                    Button { store.showMain(.health) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Label(inc.title, systemImage: inc.kind.icon).font(.callout.weight(.medium))
                            Text(inc.summary).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            } else {
                ProgressView().frame(maxWidth: .infinity)
            }
            Divider()
            shortcuts
            Divider()
            footer
        }
        .padding(14)
        .frame(width: 340)
        .onAppear {
            battery = SystemInfo.battery()
            disk = DiskInfo.current()
        }
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text(SystemInfo.modelName).font(.headline).lineLimit(1)
                Text("\(SystemInfo.chip) · \(SystemInfo.macOS)").font(.caption).foregroundStyle(.secondary)
                Text("Up \(SystemInfo.uptime) · \(SystemInfo.cores)").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if let s = monitor.latest {
                Text(s.thermal.label)
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(Capsule().fill(s.thermal.color.opacity(0.2)))
                    .foregroundStyle(s.thermal.color)
            }
        }
    }

    private func gauges(_ s: Snapshot) -> some View {
        Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 7) {
            GridRow {
                Label("CPU", systemImage: "cpu").foregroundStyle(.secondary)
                ShareBar(fraction: s.cpuTotal / 100, tint: s.cpuTotal > 75 ? .orange : .accentColor)
                Text(Format.percent(s.cpuTotal)).monospacedDigit().gridColumnAlignment(.trailing)
            }
            GridRow {
                Label("Memory", systemImage: "memorychip").foregroundStyle(.secondary)
                ShareBar(fraction: Double(s.memUsed) / Double(max(1, s.memTotal)), tint: s.memPressure >= 2 ? .orange : .accentColor)
                Text("\(Format.bytes(s.memUsed))").monospacedDigit()
            }
            GridRow {
                Label("Disk", systemImage: "internaldrive").foregroundStyle(.secondary)
                ShareBar(fraction: Double(disk.used) / Double(max(1, disk.total)), tint: disk.available < 20_000_000_000 ? .orange : .accentColor)
                Text("\(Format.bytes(disk.available)) free").monospacedDigit()
            }
            if let pct = s.batteryPercent {
                GridRow {
                    Label("Battery", systemImage: s.charging ? "battery.100.bolt" : "battery.75").foregroundStyle(.secondary)
                    ShareBar(fraction: Double(pct) / 100, tint: pct < 20 ? .red : .green)
                    Text("\(pct)%").monospacedDigit()
                }
            }
            GridRow {
                Label("Network", systemImage: "arrow.up.arrow.down").foregroundStyle(.secondary)
                Text("↓ \(rate(s.netIn))   ↑ \(rate(s.netOut))").monospacedDigit().gridCellColumns(2)
            }
        }
        .font(.callout)
        .safeAreaInset(edge: .bottom) {
            if let b = battery {
                let parts = [b.healthPercent.map { "Battery health \($0)%" },
                             b.cycles.map { "\($0) cycles" },
                             (s.batteryTempC ?? b.temperatureC).map { "\(Int($0.rounded()))°C" },
                             s.charging ? "charging" : nil].compactMap { $0 }
                Text(parts.joined(separator: " · "))
                .font(.caption).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func busiest(_ s: Snapshot) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("Busiest right now").font(.caption).foregroundStyle(.secondary)
            ForEach(s.apps.prefix(4)) { a in
                HStack {
                    Text(a.group).lineLimit(1)
                    Spacer()
                    Text(Format.bytes(a.memory)).font(.caption).foregroundStyle(.tertiary)
                    Text(Format.percent(a.cpu)).monospacedDigit().foregroundStyle(a.cpu > 100 ? .orange : .secondary)
                        .frame(width: 50, alignment: .trailing)
                }
                .font(.callout)
                .help(ProcessCatalog.explain(group: a.group, names: a.sampleNames).what)
            }
        }
    }

    private var shortcuts: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
            ShortcutButton(title: "Clean Up", icon: "sparkles") {
                store.showMain(.cleanup)
                if store.cleanup.lastScan == nil { Task { await store.cleanup.scan() } }
            }
            ShortcutButton(title: "Diagnose", icon: "stethoscope") {
                store.autoDiagnose = true
                store.showMain(.health)
            }
            ShortcutButton(title: "Space", icon: "chart.pie") { store.showMain(.explorer) }
            ShortcutButton(title: "Big Files", icon: "doc.badge.clock") { store.showMain(.largeFiles) }
            ShortcutButton(title: "Uninstall", icon: "xmark.app") { store.showMain(.apps) }
            ShortcutButton(title: "Activity", icon: "waveform.path.ecg") {
                NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app"))
            }
        }
    }

    private var footer: some View {
        HStack {
            Button("Open Mac Buddy") { store.showMain() }
            Text(HotKey.display).font(.caption).foregroundStyle(.tertiary)
            Spacer()
            if let s = monitor.latest {
                Text("uses \(Format.percent(s.selfCPU, digits: 1)) CPU").font(.caption2).foregroundStyle(.tertiary)
            }
            SettingsLink { Image(systemName: "gearshape") }.buttonStyle(.borderless)
            Button { NSApp.terminate(nil) } label: { Image(systemName: "power") }.buttonStyle(.borderless).help("Quit Mac Buddy")
        }
    }

    private func rate(_ bps: Double) -> String { Format.bytes(Int64(bps)) + "/s" }
}

struct ShortcutButton: View {
    let title: String
    let icon: String
    let action: () -> Void
    @ViewState private var hover = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon).font(.title3)
                Text(title).font(.caption)
            }
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(hover ? 0.12 : 0.06)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}
