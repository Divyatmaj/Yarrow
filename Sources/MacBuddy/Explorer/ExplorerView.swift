import SwiftUI
import Charts

struct ExplorerView: View {
    @Environment(ExplorerModel.self) private var model
    @ViewState private var toTrash: FolderNode?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 14) {
                SectionHeader(title: "Space Explorer", subtitle: "See exactly where your space goes. Click a folder to look inside.")
                HStack {
                    breadcrumbs
                    Spacer()
                    Menu("Start from") {
                        Button("Home folder") { model.setRoot(.home) }
                        Button("Whole disk") { model.setRoot(URL(fileURLWithPath: "/")) }
                        Button("Applications") { model.setRoot(URL(fileURLWithPath: "/Applications")) }
                        Button("Library (app data)") { model.setRoot(.home.sub("Library")) }
                    }
                    .fixedSize()
                }
            }
            .padding(24)
            Divider()
            HStack(alignment: .top, spacing: 0) {
                list
                Divider()
                chart.frame(width: 300).padding()
            }
        }
        .task { if model.nodes.isEmpty { await model.load() } }
        .confirmationDialog("Move “\(toTrash?.name ?? "")” to the Trash?", isPresented: Binding(get: { toTrash != nil }, set: { if !$0 { toTrash = nil } })) {
            Button("Move to Trash", role: .destructive) { if let n = toTrash { Task { await model.trash(n) } } }
        } message: {
            Text("\(Format.bytes(toTrash?.size ?? 0)). You can restore it from the Trash.")
        }
    }

    private var breadcrumbs: some View {
        HStack(spacing: 4) {
            ForEach(Array(model.path.enumerated()), id: \.offset) { i, url in
                if i > 0 { Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary) }
                Button(i == 0 ? Format.shortPath(url) : url.lastPathComponent) { model.goTo(index: i) }
                    .buttonStyle(.link)
                    .disabled(i == model.path.count - 1)
            }
        }
        .lineLimit(1)
    }

    private var list: some View {
        let maxSize = Double(model.nodes.first?.size ?? 1)
        return List(model.nodes) { node in
            HStack(spacing: 10) {
                Image(systemName: node.isDirectory ? "folder.fill" : "doc").foregroundStyle(node.isDirectory ? Color.accentColor : .secondary)
                    .frame(width: 20)
                Text(node.name).lineLimit(1).truncationMode(.middle).frame(minWidth: 180, alignment: .leading)
                if let s = node.size {
                    ShareBar(fraction: Double(s) / max(1, maxSize)).frame(maxWidth: 220)
                    Text(Format.bytes(s)).font(.callout.monospacedDigit()).frame(width: 80, alignment: .trailing)
                } else {
                    Spacer()
                    ProgressView().controlSize(.mini)
                }
                Button { FileActions.reveal(node.url) } label: { Image(systemName: "magnifyingglass") }
                    .buttonStyle(.borderless).help("Show in Finder")
                Button { toTrash = node } label: { Image(systemName: "trash") }
                    .buttonStyle(.borderless).help("Move to Trash")
            }
            .contentShape(Rectangle())
            .onTapGesture { if node.isDirectory { model.open(node.url) } }
        }
        .listStyle(.inset)
    }

    private var chart: some View {
        let sized = model.nodes.filter { ($0.size ?? 0) > 0 }
        let top = Array(sized.prefix(7))
        let rest = sized.dropFirst(7).reduce(Int64(0)) { $0 + ($1.size ?? 0) }
        var slices = top.map { (name: $0.name, size: $0.size ?? 0) }
        if rest > 0 { slices.append(("Everything else", rest)) }
        return VStack(alignment: .leading, spacing: 12) {
            Text(Format.bytes(model.total)).font(.title.weight(.semibold).monospacedDigit())
            Text(model.pending > 0 ? "Measuring \(model.pending) item\(model.pending == 1 ? "" : "s")…" : "in \(Format.shortPath(model.current))")
                .foregroundStyle(.secondary)
            Chart(slices, id: \.name) { s in
                SectorMark(angle: .value("Size", s.size), innerRadius: .ratio(0.6), angularInset: 1)
                    .foregroundStyle(by: .value("Item", s.name))
            }
            .chartLegend(position: .bottom, alignment: .leading)
            .frame(height: 320)
            Spacer()
        }
    }
}
