import AppKit

/// Every removal goes through here. By default items are moved to the Trash so
/// any mistake can be undone from Finder; every action is written to a history log.
enum FileActions {
    struct Outcome {
        var freed: Int64 = 0
        var removed = 0
        var failures: [(URL, String)] = []
    }

    struct HistoryRecord: Codable, Identifiable {
        var id = UUID()
        let date: Date
        let path: String
        let bytes: Int64
        let permanent: Bool
        let reason: String
    }

    static func moveToTrash(_ items: [(url: URL, size: Int64)], reason: String) -> Outcome {
        var out = Outcome()
        var records: [HistoryRecord] = []
        for item in items {
            do {
                try FileManager.default.trashItem(at: item.url, resultingItemURL: nil)
                out.freed += item.size
                out.removed += 1
                records.append(.init(date: Date(), path: item.url.path, bytes: item.size, permanent: false, reason: reason))
            } catch {
                out.failures.append((item.url, error.localizedDescription))
            }
        }
        appendHistory(records)
        return out
    }

    /// Only used for things that cannot go to the Trash (e.g. emptying the Trash itself).
    static func deletePermanently(_ items: [(url: URL, size: Int64)], reason: String) -> Outcome {
        var out = Outcome()
        var records: [HistoryRecord] = []
        for item in items {
            do {
                try FileManager.default.removeItem(at: item.url)
                out.freed += item.size
                out.removed += 1
                records.append(.init(date: Date(), path: item.url.path, bytes: item.size, permanent: true, reason: reason))
            } catch {
                out.failures.append((item.url, error.localizedDescription))
            }
        }
        appendHistory(records)
        return out
    }

    static func reveal(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    // MARK: history

    private static var historyURL: URL { Prefs.supportDirectory.appendingPathComponent("history.json") }

    static func loadHistory() -> [HistoryRecord] {
        guard let data = try? Data(contentsOf: historyURL) else { return [] }
        return (try? JSONDecoder().decode([HistoryRecord].self, from: data)) ?? []
    }

    private static func appendHistory(_ records: [HistoryRecord]) {
        guard !records.isEmpty else { return }
        var all = loadHistory() + records
        if all.count > 2000 { all.removeFirst(all.count - 2000) }
        if let data = try? JSONEncoder().encode(all) { try? data.write(to: historyURL, options: .atomic) }
    }
}
