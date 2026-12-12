import SwiftUI

struct StartupView: View {
    @Environment(StartupModel.self) private var model

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                SectionHeader(title: "Startup Items", subtitle: "Background helpers that start on their own. Each one costs a little memory, battery and boot time — and some keep running forever.")
                HStack {
                    Button("Open Login Items settings") {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension")!)
                    }
                    Button("Refresh") { Task { await model.load() } }
                    Spacer()
                }
                if let m = model.message { Label(m, systemImage: "checkmark.circle").foregroundStyle(.green) }
                let broken = model.items.filter(\.isBroken)
                if !broken.isEmpty {
                    Label("\(broken.count) item\(broken.count == 1 ? " points" : "s point") to a program that no longer exists — leftovers from deleted apps, safe to remove.", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                }
                ForEach(model.items) { item in
                    Card {
                        HStack(alignment: .top, spacing: 12) {
                            Image(systemName: item.isBroken ? "exclamationmark.triangle.fill" : (item.keepAlive ? "infinity.circle" : "power.circle"))
                                .font(.title2).foregroundStyle(item.isBroken ? .orange : .accentColor)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(item.label).font(.headline)
                                Text(item.program ?? "—").font(.caption.monospaced()).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                                HStack(spacing: 10) {
                                    Text(item.scope.rawValue)
                                    if item.runAtLoad { Text("· Starts at login") }
                                    if item.keepAlive { Text("· Always kept running") }
                                    if item.isBroken { Text("· Program missing").foregroundStyle(.orange) }
                                }
                                .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button { FileActions.reveal(item.url) } label: { Image(systemName: "magnifyingglass") }.buttonStyle(.borderless)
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
            .padding(24)
        }
        .task { await model.load() }
    }
}
