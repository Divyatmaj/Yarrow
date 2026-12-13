import SwiftUI
import Charts

struct DiskInfo {
    let total: Int64
    let available: Int64
    var used: Int64 { total - available }

    static func current() -> DiskInfo {
        let v = try? URL.home.resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey])
        return DiskInfo(total: Int64(v?.volumeTotalCapacity ?? 0), available: v?.volumeAvailableCapacityForImportantUsage ?? 0)
    }
}

struct OverviewView: View {
    @Environment(AppStore.self) private var store
    @Environment(MonitorModel.self) private var monitor
    @Environment(CleanupModel.self) private var cleanup
    @ViewState private var disk = DiskInfo.current()
    @ViewState private var insights: [Insight]?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                SectionHeader(title: "Hi there 👋", subtitle: "Here's how your Mac is doing.")
                HStack(alignment: .top, spacing: 16) {
                    diskCard
                    VStack(spacing: 16) {
                        healthCard
                        cleanupCard
                    }
                }
                insightsSection
            }
            .padding(24)
        }
        .task {
            disk = DiskInfo.current()
            if insights == nil { insights = await DiskWalker.background { Insights.gather() } }
        }
    }

    private var diskCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                Text("Storage").font(.headline)
                Chart {
                    SectorMark(angle: .value("Used", disk.used), innerRadius: .ratio(0.68), angularInset: 2)
                        .foregroundStyle(Color.accentColor)
                    SectorMark(angle: .value("Free", disk.available), innerRadius: .ratio(0.68), angularInset: 2)
                        .foregroundStyle(Color.primary.opacity(0.1))
                }
                .frame(height: 200)
                .overlay {
                    VStack {
                        Text(Format.bytes(disk.available)).font(.title2.weight(.semibold).monospacedDigit())
                        Text("free of \(Format.bytes(disk.total))").font(.caption).foregroundStyle(.secondary)
                    }
                }
                Button("Explore what's using space") { store.section = .explorer }.buttonStyle(.link)
            }
        }
        .frame(width: 320)
    }

    private var healthCard: some View {
        Card {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Right now").font(.headline)
                    if let s = monitor.latest {
                        HStack(spacing: 18) {
                            Label(Format.percent(s.cpuTotal) + " CPU", systemImage: "cpu")
                            Label(Format.bytes(s.memUsed) + " memory", systemImage: "memorychip")
                            Label(s.thermal.label, systemImage: "thermometer.medium").foregroundStyle(s.thermal.color)
                        }
                        if let top = s.apps.first, top.cpu > 20 {
                            Text("Busiest: \(top.group) (\(Int(top.cpu))% CPU)").font(.callout).foregroundStyle(.secondary)
                        }
                    } else {
                        Text("Measuring…").foregroundStyle(.secondary)
                    }
                    if let inc = monitor.incidents.first {
                        Divider()
                        Label("\(inc.title) — \(Format.ago(inc.date))", systemImage: inc.kind.icon).font(.callout)
                        Text(inc.summary).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Button("Details") { store.section = .health }
            }
        }
    }

    private var cleanupCard: some View {
        Card {
            HStack {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Smart Cleanup").font(.headline)
                    if cleanup.isScanning {
                        HStack { ProgressView().controlSize(.small); Text(cleanup.status).foregroundStyle(.secondary) }
                    } else if cleanup.lastScan != nil {
                        Text("\(Format.bytes(cleanup.totalBytes)) can be reclaimed").font(.title3.weight(.semibold))
                    } else {
                        Text("Find caches, build leftovers and old installers you can safely remove.").foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Button(cleanup.lastScan == nil ? "Scan" : "Review") {
                    store.section = .cleanup
                    if cleanup.lastScan == nil { Task { await cleanup.scan() } }
                }
                .buttonStyle(.borderedProminent)
            }
        }
    }

    @ViewBuilder private var insightsSection: some View {
        Text("Recommendations").font(.title2.weight(.semibold))
        if let insights {
            if insights.isEmpty {
                Text("Nothing stands out — nice and tidy.").foregroundStyle(.secondary)
            }
            ForEach(insights) { i in
                Card {
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: i.icon).font(.title2).foregroundStyle(Color.accentColor).frame(width: 30)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(i.title).font(.headline)
                            Text(i.detail).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer()
                        if let s = i.section { Button("Open") { store.section = s } }
                    }
                }
            }
        } else {
            HStack { ProgressView().controlSize(.small); Text("Looking around…").foregroundStyle(.secondary) }
        }
    }
}
