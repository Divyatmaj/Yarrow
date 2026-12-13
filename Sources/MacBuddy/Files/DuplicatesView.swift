import SwiftUI

struct DuplicatesView: View {
    @Environment(DuplicatesModel.self) private var model
    @ViewState private var confirming = false

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 14) {
                PageHeader(title: "Duplicates", subtitle: "Files that are byte-for-byte identical. Yarrow picks one copy to keep in each group (preferring the original, not the one in Downloads) — you can change it.")
                HStack(spacing: 14) {
                    Button {
                        let panel = NSOpenPanel()
                        panel.canChooseDirectories = true
                        panel.canChooseFiles = false
                        panel.directoryURL = model.root
                        if panel.runModal() == .OK, let u = panel.url { model.root = u }
                    } label: { Label(Format.shortPath(model.root), systemImage: "folder") }
                    Picker("Ignore files under", selection: $model.minSizeKB) {
                        Text("100 KB").tag(100); Text("1 MB").tag(1024); Text("10 MB").tag(10_240); Text("100 MB").tag(102_400)
                    }
                    .fixedSize()
                    Spacer()
                    if model.isScanning {
                        ProgressView().controlSize(.small)
                        Text(model.status).foregroundStyle(.secondary).lineLimit(1)
                        Button("Stop") { model.cancel() }
                    } else {
                        Button(model.groups.isEmpty ? "Find duplicates" : "Scan again") { Task { await model.scan() } }
                            .buttonStyle(AppButtonStyle(kind: model.groups.isEmpty ? .primary : .secondary))
                        Button("Move \(Format.bytes(model.selectedBytes)) to Trash") { confirming = true }
                            .buttonStyle(.destructive).disabled(model.selected.isEmpty)
                    }
                }
                if let r = model.lastResult { Notice(kind: .done, text: r) }
                else if !model.groups.isEmpty {
                    Text("\(model.groups.count) groups · \(Format.bytes(model.wasted)) taken up by extra copies").font(.headline)
                }
            }
            .padding(Space.page)
            Divider()
            if model.groups.isEmpty && !model.isScanning {
                EmptyStateView(icon: "square.on.square", title: "No duplicates found yet",
                               message: "Yarrow compares sizes first, then the start and end of files, and only fully reads files that could be identical — so it stays light even on big folders.")
            } else {
                List {
                    ForEach(model.groups) { g in
                        Section {
                            ForEach(g.files) { f in
                                HStack {
                                    Checkbox(state: model.selected.contains(f.id), label: f.url.lastPathComponent) {
                                        if model.selected.remove(f.id) == nil { model.selected.insert(f.id) }
                                    }
                                    RowLabel(title: Format.shortPath(f.url), detail: "Modified \(Format.ago(f.modified))")
                                    Spacer()
                                    if !model.selected.contains(f.id) { Text("Keep").font(.caption.weight(.semibold)).foregroundStyle(.secondary) }
                                    IconButton(symbol: "magnifyingglass", label: "Show in Finder") { FileActions.reveal(f.url) }
                                }
                            }
                        } header: {
                            HStack {
                                Text("\(g.files.count) copies · \(Format.bytes(g.size)) each")
                                if model.isKeepingAll(g) { Text("All copies selected — this group will be skipped").foregroundStyle(Color.warning) }
                                Spacer()
                                Text("\(Format.bytes(g.wasted)) extra")
                            }
                        }
                    }
                }
                .scrollContentBackground(.hidden)
            }
        }
        .confirmationDialog("Move \(model.selected.count) duplicate(s) to the Trash?", isPresented: $confirming) {
            Button("Move to Trash", role: .destructive) { Task { await model.trashSelected() } }
        } message: { Text("At least one copy of every file is always kept.") }
    }
}
