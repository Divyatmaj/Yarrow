import SwiftUI

struct AppsView: View {
    @Environment(AppsModel.self) private var model
    @ViewState private var sort = [KeyPathComparator(\InstalledApp.size, order: .reverse)]

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 14) {
                PageHeader(title: "Apps", subtitle: "How big each app is, when you last opened it, and a clean uninstall that also removes the files it leaves behind.")
                HStack {
                    Toggle("Only apps not opened in", isOn: $model.onlyUnused)
                    Picker("", selection: $model.unusedDays) {
                        Text("30 days").tag(30); Text("90 days").tag(90); Text("6 months").tag(180); Text("1 year").tag(365)
                    }
                    .labelsHidden().fixedSize().disabled(!model.onlyUnused)
                    Spacer()
                    if model.isScanning { ProgressView().controlSize(.small) }
                    Button("Refresh") { Task { await model.scan() } }.disabled(model.isScanning)
                }
                if let m = model.message { Notice(kind: .info, text: m) }
                let total = model.visible.reduce(Int64(0)) { $0 + $1.size }
                if !model.apps.isEmpty { Text("\(model.visible.count) apps · \(Format.bytes(total))").font(.headline) }
            }
            .padding(Space.page)
            Divider()
            Table(model.visible.sorted(using: sort), sortOrder: $sort) {
                TableColumn("App", value: \.name) { a in
                    RowLabel(file: a.url.path, title: a.name, detail: a.version)
                }
                TableColumn("Size", value: \.size) { a in Text(Format.bytes(a.size)).monospacedDigit() }.width(90)
                TableColumn("Last opened") { a in
                    if let used = a.lastUsed {
                        Text(Format.ago(used))
                    } else {
                        Text("No record").foregroundStyle(.secondary)
                            .help("macOS hasn't recorded when this app was last opened (common for apps that update themselves).")
                    }
                }.width(140)
                TableColumn("") { a in
                    HStack {
                        IconButton(symbol: "magnifyingglass", label: "Show in Finder") { FileActions.reveal(a.url) }
                        if !a.isApple {
                            Button("Uninstall…") { Task { await model.prepareUninstall(a) } }.controlSize(.small)
                        }
                    }
                }.width(130)
            }
            .scrollContentBackground(.hidden)
        }
        .task { if model.apps.isEmpty { await model.scan() } }
        .sheet(item: $model.uninstalling) { app in UninstallSheet(app: app) }
    }
}

struct UninstallSheet: View {
    @Environment(AppsModel.self) private var model
    let app: InstalledApp

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(nsImage: NSWorkspace.shared.icon(forFile: app.url.path)).resizable().frame(width: 48, height: 48)
                VStack(alignment: .leading) {
                    Text("Uninstall \(app.name)").font(.title2.weight(.semibold))
                    Text("The app and the selected leftovers will be moved to the Trash.").foregroundStyle(.secondary)
                }
            }
            Text("App: \(Format.bytes(app.size))").font(.headline)
            if model.loadingLeftovers {
                ProgressView("Looking for leftover files…")
            } else if model.leftovers.isEmpty {
                Text("No leftover files found in your Library.").foregroundStyle(.secondary)
            } else {
                Text("Leftovers: \(Format.bytes(model.leftovers.filter { model.leftoverSelection.contains($0.id) }.reduce(0) { $0 + $1.size }))").font(.headline)
                List(model.leftovers) { l in
                    HStack {
                        Checkbox(state: model.leftoverSelection.contains(l.id), label: l.url.lastPathComponent) {
                            if model.leftoverSelection.remove(l.id) == nil { model.leftoverSelection.insert(l.id) }
                        }
                        RowLabel(title: Format.shortPath(l.url))
                        Spacer()
                        Text(Format.bytes(l.size)).monospacedDigit().foregroundStyle(.secondary)
                    }
                }
                .frame(height: 200)
            }
            HStack {
                Spacer()
                Button("Cancel") { model.uninstalling = nil }.keyboardShortcut(.cancelAction)
                Button("Uninstall") { Task { await model.confirmUninstall() } }
                    .buttonStyle(.destructive).disabled(model.loadingLeftovers)
            }
        }
        .padding(Space.page)
        .frame(width: 560)
        .buttonStyle(.app)
    }
}
