import SwiftUI

struct StartupView: View {
    @Environment(StartupModel.self) private var model

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                PageHeader(title: "Startup Items", subtitle: "Background helpers that start on their own. Each one costs a little memory, battery and boot time — and some keep running forever.")
                HStack {
                    Button("Open Login Items settings") {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension")!)
                    }
                    Button("Refresh") { Task { await model.load() } }
                    Spacer()
                }
                if let m = model.message { Notice(kind: .done, text: m) }
                let broken = model.items.filter(\.isBroken)
                if !broken.isEmpty {
                    Notice(kind: .warning, text: "\(broken.count) item\(broken.count == 1 ? " points" : "s point") to a program that no longer exists — leftovers from deleted apps, safe to remove.")
                }
                ForEach(model.items) { item in
                    Card {
                        HStack(spacing: Space.m) {
                            RowLabel(symbol: item.isBroken ? "exclamationmark.triangle.fill" : (item.keepAlive ? "infinity.circle" : "power.circle"),
                                     title: item.label, detail: facts(item), tint: item.isBroken ? .warning : .secondary)
                                .help(item.program ?? "No program listed")
                            Spacer()
                            IconButton(symbol: "magnifyingglass", label: "Show in Finder") { FileActions.reveal(item.url) }
                            if item.scope == .user {
                                Button("Remove") { Task { await model.remove(item) } }
                            } else {
                                Text("Needs admin").font(.caption).foregroundStyle(.secondary)
                                    .help("System-wide items need an administrator password. Remove them in Finder, or turn them off in Login Items settings.")
                            }
                        }
                    }
                }
            }
            .padding(Space.page)
        }
        .task { await model.load() }
    }

    private func facts(_ item: StartupItem) -> String {
        [item.scope.rawValue, item.runAtLoad ? "Starts at login" : nil, item.keepAlive ? "Always kept running" : nil,
         item.isBroken ? "Program missing" : nil, item.program].compactMap { $0 }.joined(separator: " · ")
    }
}
