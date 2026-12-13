import SwiftUI

struct HistoryView: View {
    @ViewState private var records: [FileActions.HistoryRecord] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                PageHeader(title: "Cleanup History", subtitle: "Everything Yarrow has removed. Items moved to the Trash can be restored from Finder until you empty it.")
                Text("Total freed: \(Format.bytes(records.reduce(0) { $0 + $1.bytes }))").font(.headline)
            }
            .padding(Space.page)
            Divider()
            if records.isEmpty {
                EmptyStateView(icon: "clock.arrow.circlepath", title: "Nothing removed yet", message: "Your cleanups will be listed here.")
            } else {
                Table(records) {
                    TableColumn("When") { r in Text(Format.time(r.date)) }.width(150)
                    TableColumn("Item") { r in Text(Format.shortPath(URL(fileURLWithPath: r.path))).lineLimit(1).truncationMode(.middle) }
                    TableColumn("Why") { r in Text(r.reason) }.width(180)
                    TableColumn("Size") { r in Text(Format.bytes(r.bytes)).monospacedDigit() }.width(80)
                    TableColumn("") { r in Text(r.permanent ? "Deleted" : "In Trash").font(.caption).foregroundStyle(.secondary) }.width(70)
                }
                .scrollContentBackground(.hidden)
            }
        }
        .onAppear { records = FileActions.loadHistory().reversed() }
    }
}
