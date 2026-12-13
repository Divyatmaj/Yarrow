import SwiftUI

struct LargeFilesView: View {
    @Environment(LargeFilesModel.self) private var model
    @ViewState private var sort = [KeyPathComparator(\FoundFile.size, order: .reverse)]
    @ViewState private var confirming = false

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 14) {
                SectionHeader(title: "Large & Old Files", subtitle: "Big files in your home folder, and how long since you last opened them. App data in ~/Library is skipped on purpose.")
                HStack(spacing: 16) {
                    Picker("At least", selection: $model.minSizeMB) {
                        ForEach([50, 100, 200, 500, 1000, 5000], id: \.self) { Text($0 >= 1000 ? "\($0 / 1000) GB" : "\($0) MB").tag($0) }
                    }
                    .fixedSize()
                    Toggle("Not opened in", isOn: $model.onlyStale)
                    Picker("", selection: $model.staleDays) {
                        Text("30 days").tag(30); Text("90 days").tag(90); Text("6 months").tag(180); Text("1 year").tag(365)
                    }
                    .labelsHidden().fixedSize().disabled(!model.onlyStale)
                    Spacer()
                    if model.isScanning {
                        ProgressView().controlSize(.small)
                        Button("Stop") { model.cancel() }
                    } else {
                        Button(model.files.isEmpty ? "Scan" : "Rescan") { Task { await model.scan() } }
                    }
                    Button("Move \(Format.bytes(model.selectedBytes)) to Trash") { confirming = true }
                        .buttonStyle(.borderedProminent).disabled(model.selected.isEmpty)
                }
                if let r = model.lastResult { Label(r, systemImage: "checkmark.circle.fill").foregroundStyle(.green) }
            }
            .padding(24)
            Divider()
            if model.files.isEmpty && !model.isScanning {
                EmptyStateView(icon: "doc.badge.clock", title: "Find space hogs", message: "Scan to list every big file in your home folder. Nothing is deleted unless you choose it.")
            } else {
                Table(model.visible.sorted(using: sort), selection: $model.selected, sortOrder: $sort) {
                    TableColumn("Name", value: \.name) { f in
                        VStack(alignment: .leading, spacing: 1) {
                            Text(f.name).lineLimit(1)
                            Text(Format.shortPath(f.url.deletingLastPathComponent())).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                        }
                    }
                    TableColumn("Kind", value: \.kind).width(80)
                    TableColumn("Size", value: \.size) { f in Text(Format.bytes(f.size)).monospacedDigit() }.width(90)
                    TableColumn("Last used", value: \.lastUsed) { f in Text(Format.ago(f.lastUsed)) }.width(130)
                    TableColumn("") { f in
                        Button { FileActions.reveal(f.url) } label: { Image(systemName: "magnifyingglass") }.buttonStyle(.borderless)
                    }.width(30)
                }
            }
        }
        .confirmationDialog("Move \(model.selected.count) file(s) to the Trash?", isPresented: $confirming) {
            Button("Move to Trash", role: .destructive) { Task { await model.trashSelected() } }
        }
    }
}
