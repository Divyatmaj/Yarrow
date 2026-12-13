import SwiftUI

struct CleanupView: View {
    @Environment(CleanupModel.self) private var model
    @ViewState private var expanded: Set<String> = []
    @ViewState private var confirming = false

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 16) {
                SectionHeader(title: "Smart Cleanup",
                              subtitle: "Space that's safe to reclaim — caches, build leftovers, old installers. Everything goes to the Trash first, so nothing is lost by accident.")
                header
            }
            .padding(24)
            Divider()
            content
        }
        .confirmationDialog("Clean \(Format.bytes(model.selectedBytes))?", isPresented: $confirming) {
            Button("Clean", role: .destructive) { Task { await model.cleanSelected() } }
        } message: {
            Text(confirmText)
        }
    }

    private var confirmText: String {
        let permanent = model.categories.contains { $0.rule.permanent && $0.items.contains { model.selected.contains($0.id) } }
        return permanent
            ? "Selected items will be moved to the Trash. Items already in the Trash will be deleted permanently."
            : "Selected items will be moved to the Trash. You can restore them from there."
    }

    @ViewBuilder private var header: some View {
        HStack(spacing: 12) {
            if model.isScanning || model.isCleaning {
                ProgressView().controlSize(.small)
                Text(model.status).foregroundStyle(.secondary)
                Spacer()
                if model.isScanning { Button("Stop") { model.cancel() } }
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    if let outcome = model.lastOutcome {
                        Label(outcome, systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    } else if model.lastScan != nil {
                        Text("Found \(Format.bytes(model.totalBytes)) you could reclaim").font(.headline)
                    } else {
                        Text("Run a scan to see what can go.").foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Button(model.lastScan == nil ? "Scan" : "Rescan") { Task { await model.scan() } }
                    .controlSize(.large)
                if !model.categories.isEmpty {
                    Button("Clean \(Format.bytes(model.selectedBytes))") { confirming = true }
                        .controlSize(.large)
                        .buttonStyle(.borderedProminent)
                        .disabled(model.selected.isEmpty)
                }
            }
        }
    }

    @ViewBuilder private var content: some View {
        if model.categories.isEmpty && !model.isScanning {
            EmptyStateView(icon: "sparkles", title: model.lastScan == nil ? "Ready when you are" : "All clean",
                           message: model.lastScan == nil
                           ? "Scanning reads folder sizes only. It runs on the low-power cores so it won't heat up your Mac."
                           : "Nothing worth cleaning right now.")
        } else {
            List {
                ForEach(model.categories) { cat in
                    categoryRow(cat)
                    if expanded.contains(cat.id) {
                        ForEach(cat.items.prefix(200)) { item in itemRow(item) }
                        if cat.items.count > 200 {
                            Text("+ \(cat.items.count - 200) more").font(.caption).foregroundStyle(.secondary).padding(.leading, 44)
                        }
                    }
                }
            }
            .listStyle(.inset)
        }
    }

    private func categoryRow(_ cat: JunkCategory) -> some View {
        HStack(alignment: .top, spacing: 12) {
            TriCheckbox(state: model.state(of: cat)) { model.toggle(category: cat) }
            Image(systemName: cat.rule.icon).font(.title2).frame(width: 30).foregroundStyle(Color.accentColor)
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(cat.rule.title).font(.headline)
                    SafetyBadge(safety: cat.rule.safety)
                    if cat.rule.permanent {
                        Text("Permanent").font(.caption2.weight(.semibold)).foregroundStyle(.red)
                    }
                }
                Text(cat.rule.detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            VStack(alignment: .trailing) {
                Text(Format.bytes(cat.total)).font(.headline.monospacedDigit())
                Button(expanded.contains(cat.id) ? "Hide \(cat.items.count)" : "Show \(cat.items.count)") {
                    if expanded.contains(cat.id) { expanded.remove(cat.id) } else { expanded.insert(cat.id) }
                }
                .buttonStyle(.link).font(.caption)
            }
        }
        .padding(.vertical, 6)
    }

    private func itemRow(_ item: JunkItem) -> some View {
        HStack(spacing: 10) {
            Toggle("", isOn: Binding(
                get: { model.selected.contains(item.id) },
                set: { on in if on { model.selected.insert(item.id) } else { model.selected.remove(item.id) } }))
                .labelsHidden().toggleStyle(.checkbox)
            Text(Format.shortPath(item.url)).lineLimit(1).truncationMode(.middle).font(.callout)
            Spacer()
            Text(Format.bytes(item.size)).font(.callout.monospacedDigit()).foregroundStyle(.secondary)
            Button { FileActions.reveal(item.url) } label: { Image(systemName: "magnifyingglass") }
                .buttonStyle(.borderless).help("Show in Finder")
        }
        .padding(.leading, 44)
    }
}
