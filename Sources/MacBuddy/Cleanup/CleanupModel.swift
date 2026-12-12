import AppKit
import Observation

struct JunkItem: Identifiable, Hashable, Sendable {
    var id: String { url.path }
    let url: URL
    let size: Int64
}

struct JunkCategory: Identifiable, Sendable {
    let rule: JunkRule
    var items: [JunkItem]
    var id: String { rule.id }
    var total: Int64 { items.reduce(0) { $0 + $1.size } }
}

@MainActor @Observable
final class CleanupModel {
    var categories: [JunkCategory] = []
    var selected: Set<String> = []
    var isScanning = false
    var isCleaning = false
    var status = ""
    var lastScan: Date?
    var lastOutcome: String?
    private var token = CancelToken()

    var selectedBytes: Int64 {
        categories.flatMap(\.items).filter { selected.contains($0.id) }.reduce(0) { $0 + $1.size }
    }
    var totalBytes: Int64 { categories.reduce(0) { $0 + $1.total } }

    func scan() async {
        guard !isScanning else { return }
        isScanning = true
        lastOutcome = nil
        token = CancelToken()
        let ctx = ScanContext(
            runningBundleIDs: Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier)),
            token: token)
        var results: [JunkCategory] = []
        var seen = Set<String>()
        for rule in JunkCatalog.rules {
            if token.isCancelled { break }
            status = "Checking \(rule.title.lowercased())…"
            let items: [JunkItem] = await DiskWalker.background {
                rule.resolve(ctx).compactMap { url in
                    if ctx.token.isCancelled { return nil }
                    let s = DiskWalker.size(of: url.path, isCancelled: { ctx.token.isCancelled })
                    return s > 0 ? JunkItem(url: url, size: s) : nil
                }
            }
            let unique = items.filter { item in
                // Skip anything nested inside a path an earlier rule already claimed.
                !seen.contains(where: { item.id == $0 || item.id.hasPrefix($0 + "/") })
            }.sorted { $0.size > $1.size }
            unique.forEach { seen.insert($0.id) }
            if !unique.isEmpty {
                results.append(JunkCategory(rule: rule, items: unique))
            }
        }
        categories = results.sorted { $0.total > $1.total }
        selected = Set(results.filter { $0.rule.preselected }.flatMap { $0.items.map(\.id) })
        lastScan = Date()
        status = ""
        isScanning = false
    }

    func cancel() { token.cancel() }

    func toggle(category: JunkCategory) {
        let ids = Set(category.items.map(\.id))
        if ids.isSubset(of: selected) { selected.subtract(ids) } else { selected.formUnion(ids) }
    }

    func state(of category: JunkCategory) -> Bool? {
        let ids = Set(category.items.map(\.id))
        let n = ids.intersection(selected).count
        return n == 0 ? false : (n == ids.count ? true : nil)
    }

    func cleanSelected() async {
        isCleaning = true
        var freed: Int64 = 0, removed = 0, failed = 0
        for cat in categories {
            let items = cat.items.filter { selected.contains($0.id) }.map { (url: $0.url, size: $0.size) }
            guard !items.isEmpty else { continue }
            status = "Cleaning \(cat.rule.title.lowercased())…"
            let permanent = cat.rule.permanent
            let reason = cat.rule.title
            let out = await DiskWalker.background {
                permanent ? FileActions.deletePermanently(items, reason: reason)
                          : FileActions.moveToTrash(items, reason: reason)
            }
            freed += out.freed; removed += out.removed; failed += out.failures.count
        }
        let movedToTrash = categories.contains { !$0.rule.permanent && $0.items.contains { selected.contains($0.id) } }
        var msg = "Freed \(Format.bytes(freed)) from \(removed) item\(removed == 1 ? "" : "s")."
        if movedToTrash { msg += " Items went to the Trash, so you can still restore them." }
        if failed > 0 { msg += " \(failed) item\(failed == 1 ? "" : "s") couldn't be removed (in use or protected)." }
        isCleaning = false
        status = ""
        await scan()
        lastOutcome = msg
    }
}
