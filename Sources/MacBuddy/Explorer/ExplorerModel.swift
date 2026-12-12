import Foundation
import Observation

struct FolderNode: Identifiable, Hashable, Sendable {
    var id: String { url.path }
    let url: URL
    let isDirectory: Bool
    var size: Int64?
    var name: String { url.lastPathComponent }
}

/// Space Explorer: drill down through folders sorted by size.
@MainActor @Observable
final class ExplorerModel {
    var path: [URL] = [URL.home]
    var nodes: [FolderNode] = []
    var isLoading = false
    var pending = 0
    private var cache: [String: Int64] = [:]
    private var token = CancelToken()

    var current: URL { path.last ?? URL.home }
    var total: Int64 { nodes.reduce(0) { $0 + ($1.size ?? 0) } }

    func open(_ url: URL) { path.append(url); Task { await load() } }
    func goTo(index: Int) { path = Array(path.prefix(index + 1)); Task { await load() } }
    func setRoot(_ url: URL) { path = [url]; Task { await load() } }

    func load() async {
        token.cancel()
        token = CancelToken()
        let tok = token
        let dir = current
        isLoading = true
        let fm = FileManager.default
        let urls = (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.isDirectoryKey, .isPackageKey], options: [])) ?? []
        nodes = urls.map { u in
            let v = try? u.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            let isDir = (v?.isDirectory ?? false) && !(v?.isSymbolicLink ?? false)
            return FolderNode(url: u, isDirectory: isDir, size: cache[u.path])
        }
        pending = nodes.filter { $0.size == nil }.count
        // Size the children a couple at a time: fast enough, but never pegging every core.
        let todo = nodes.filter { $0.size == nil }.map(\.url)
        let width = Prefs.gentleScanning ? 2 : 4
        await withTaskGroup(of: (String, Int64).self) { group in
            var it = todo.makeIterator()
            func addNext() -> Bool {
                guard let u = it.next() else { return false }
                group.addTask { (u.path, await DiskWalker.background { DiskWalker.size(of: u.path, isCancelled: { tok.isCancelled }) }) }
                return true
            }
            for _ in 0..<width { if !addNext() { break } }
            for await (p, size) in group {
                if tok.isCancelled { group.cancelAll(); break }
                cache[p] = size
                if let i = nodes.firstIndex(where: { $0.id == p }) { nodes[i].size = size }
                pending -= 1
                nodes.sort { ($0.size ?? -1) > ($1.size ?? -1) }
                _ = addNext()
            }
        }
        if !tok.isCancelled { isLoading = false }
    }

    func trash(_ node: FolderNode) async {
        let item = (url: node.url, size: node.size ?? 0)
        let out = await DiskWalker.background { FileActions.moveToTrash([item], reason: "Space Explorer") }
        if out.removed > 0 {
            nodes.removeAll { $0.id == node.id }
            cache[node.id] = nil
            // Parent folder sizes are now stale.
            for u in path { cache[u.path] = nil }
        }
    }
}
