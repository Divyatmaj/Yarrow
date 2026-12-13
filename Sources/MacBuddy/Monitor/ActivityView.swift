import SwiftUI

/// Everything that is running, grouped by the app it belongs to.
struct ActivityView: View {
    @Environment(ActivityModel.self) private var model
    @Environment(MonitorModel.self) private var monitor
    @ViewState private var quitting: ActivityGroup?
    @ViewState private var stopping: ProcessRow?

    private enum Line: Identifiable {
        case group(ActivityGroup), info(ActivityGroup), process(ProcessRow, ActivityGroup)
        var id: String {
            switch self {
            case .group(let g): "g" + g.id
            case .info(let g): "i" + g.id
            case .process(let p, _): "p\(p.pid)"
            }
        }
    }

    private func lines(_ groups: [ActivityGroup]) -> [Line] {
        groups.flatMap { g -> [Line] in
            guard model.open.contains(g.id) else { return [.group(g)] }
            return [.group(g), .info(g)] + model.sorted(g.processes).map { .process($0, g) }
        }
    }

    var body: some View {
        let groups = model.visible
        let most = max(1, groups.map(\.memory).max() ?? 1)
        VStack(spacing: 0) {
            header(groups).padding(24)
            Divider()
            columns.padding(.horizontal, 24).padding(.vertical, 8)
            Divider()
            if model.groups.isEmpty {
                ProgressView("Looking at what's running…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if groups.isEmpty {
                EmptyStateView(icon: "magnifyingglass", title: "Nothing matches", message: "No running app or process has “\(model.search)” in its name.")
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(lines(groups)) { line in
                            switch line {
                            case .group(let g): groupRow(g, most: most)
                            case .info(let g): info(g)
                            case .process(let p, let g): processRow(p, g)
                            }
                        }
                    }
                    .padding(.horizontal, 24).padding(.vertical, 6)
                }
            }
        }
        .onAppear { model.start() }
        .onDisappear { model.stop() }
        .confirmationDialog("Quit \(quitting?.name ?? "")?", isPresented: Binding(get: { quitting != nil }, set: { if !$0 { quitting = nil } }), presenting: quitting) { g in
            Button("Quit \(g.name)") { model.quit(g) }
        } message: { _ in Text("The app closes the normal way and can ask you to save.") }
        .confirmationDialog("Stop \(stopping?.name ?? "")?", isPresented: Binding(get: { stopping != nil }, set: { if !$0 { stopping = nil } }), presenting: stopping) { p in
            Button("Stop process", role: .destructive) { model.stop(p) }
        } message: { _ in Text("Unsaved work in this process may be lost, and the app it belongs to may misbehave until you reopen it.") }
    }

    private func header(_ groups: [ActivityGroup]) -> some View {
        @Bindable var model = model
        return VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: "Activity", subtitle: "What's running right now, grouped by app. Open an app to see its processes and what each one uses.")
            HStack(spacing: 10) {
                TextField("Find an app, process or PID", text: $model.search).textFieldStyle(.roundedBorder).frame(width: 240)
                Spacer()
                Picker("Update every", selection: $model.interval) {
                    Text("1 second").tag(1.0); Text("2 seconds").tag(2.0); Text("5 seconds").tag(5.0)
                }
                .fixedSize().disabled(model.isPaused)
                Button(model.isPaused ? "Resume" : "Pause") { model.isPaused.toggle() }
                Button { model.reload(fresh: true) } label: { Label("Reload", systemImage: "arrow.clockwise") }
                    .keyboardShortcut("r").disabled(model.isLoading)
                    .help("Read everything again now (⌘R)")
            }
            HStack(spacing: 6) {
                Text("\(model.processCount) processes in \(model.groups.count) groups").font(.headline)
                if let s = monitor.latest {
                    Text("· CPU \(Format.percent(s.cpuTotal)) of the whole chip · memory \(Format.memory(s.memUsed)) of \(Format.memory(s.memTotal))")
                        .foregroundStyle(.secondary).monospacedDigit()
                }
                Spacer()
                if model.isPaused, let d = model.updated {
                    Text("Paused at \(d.formatted(date: .omitted, time: .standard))").foregroundStyle(.orange)
                }
            }
            if let m = model.message { Label(m, systemImage: "info.circle").foregroundStyle(.secondary) }
        }
    }

    // MARK: columns

    private var columns: some View {
        HStack(spacing: 12) {
            sortButton(.name).frame(maxWidth: .infinity, alignment: .leading)
            Text("Share of memory").frame(width: 110, alignment: .leading)
            sortButton(.memory).frame(width: 84, alignment: .trailing)
            sortButton(.cpu).frame(width: 64, alignment: .trailing)
                .help("100% is one core fully busy, as in Activity Monitor")
            sortButton(.disk, title: "Disk read / write").frame(width: 170, alignment: .trailing)
            Color.clear.frame(width: 50, height: 1)
        }
        .font(.caption).foregroundStyle(.secondary)
    }

    private func sortButton(_ s: ActivityModel.Sort, title: String? = nil) -> some View {
        Button { model.sort = s } label: {
            HStack(spacing: 3) {
                Text(title ?? s.rawValue)
                if model.sort == s { Image(systemName: s == .name ? "chevron.up" : "chevron.down").imageScale(.small) }
            }
            .fontWeight(model.sort == s ? .semibold : .regular)
            .foregroundStyle(model.sort == s ? Color.primary : .secondary)
        }
        .buttonStyle(.plain)
    }

    private func figures(cpu: Double, memory: Int64, read: Double?, write: Double?) -> some View {
        HStack(spacing: 12) {
            Text(Format.memory(memory)).frame(width: 84, alignment: .trailing)
            Text(Format.percent(cpu, digits: 1)).foregroundStyle(cpu > 100 ? .orange : .primary).frame(width: 64, alignment: .trailing)
            Group {
                if let read, let write { Text("\(rate(read)) / \(rate(write))") } else { Text("not shared").foregroundStyle(.tertiary) }
            }
            .frame(width: 170, alignment: .trailing)
        }
        .monospacedDigit().lineLimit(1)
    }

    private func rate(_ bps: Double) -> String { bps < 1000 ? "0" : Format.bytes(Int64(bps)) + "/s" }

    // MARK: rows

    private func groupRow(_ g: ActivityGroup, most: Int64) -> some View {
        let isOpen = model.open.contains(g.id)
        return HStack(spacing: 12) {
            Button { model.toggle(g) } label: {
                HStack(spacing: 12) {
                    HStack(spacing: 8) {
                        Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                            .rotationEffect(.degrees(isOpen ? 90 : 0)).frame(width: 12)
                        icon(g).frame(width: 22, height: 22)
                        Text(g.name).fontWeight(.medium).lineLimit(1)
                        if g.processes.count > 1 { Text("\(g.processes.count)").font(.caption.monospacedDigit()).foregroundStyle(.secondary) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    ShareBar(fraction: Double(g.memory) / Double(most)).frame(width: 110)
                    figures(cpu: g.cpu, memory: g.memory, read: g.readRate, write: g.writeRate)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(g.name), \(g.processes.count) processes, \(Format.memory(g.memory)), \(Format.percent(g.cpu)) CPU")
            .accessibilityHint(isOpen ? "Hides its processes" : "Shows its processes")
            Group {
                if model.canQuit(g) { Button("Quit") { quitting = g }.controlSize(.small) } else { Color.clear }
            }
            .frame(width: 50, height: 20)
        }
        .padding(.vertical, 6)
    }

    @ViewBuilder private func icon(_ g: ActivityGroup) -> some View {
        if let path = g.bundlePath {
            Image(nsImage: NSWorkspace.shared.icon(forFile: path)).resizable()
        } else {
            Image(systemName: g.isSystem ? "apple.logo" : "terminal").foregroundStyle(.secondary)
        }
    }

    private func info(_ g: ActivityGroup) -> some View {
        let text = g.isSystem
            ? "Parts of macOS. Figures for processes owned by the system come from Apple's top and ps, so their memory is rounded."
            : ProcessCatalog.explain(group: g.name, names: g.processes.map(\.name)).what
        return VStack(alignment: .leading, spacing: 2) {
            Text(text)
            if let use = model.diskUse[g.id] { Text(use).monospacedDigit() }
        }
        .font(.caption).foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, 50).padding(.bottom, 4)
    }

    private func processRow(_ p: ProcessRow, _ g: ActivityGroup) -> some View {
        HStack(spacing: 12) {
            HStack(spacing: 8) {
                Text(p.name).lineLimit(1).truncationMode(.middle)
                Text(String(p.pid)).font(.caption.monospacedDigit()).foregroundStyle(.tertiary)
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 50)
            .help(p.path)
            ShareBar(fraction: Double(p.memory) / Double(max(1, g.memory)), tint: .secondary).frame(width: 110)
            figures(cpu: p.cpu, memory: p.memory, read: p.readRate, write: p.writeRate)
            Group {
                if model.canStop(p, in: g) {
                    Button { stopping = p } label: { Image(systemName: "xmark.circle") }
                        .buttonStyle(.borderless).help("Stop this process").accessibilityLabel("Stop \(p.name)")
                } else { Color.clear }
            }
            .frame(width: 50, height: 18)
        }
        .font(.callout).padding(.vertical, 3)
    }
}
