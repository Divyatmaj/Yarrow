import Foundation
import CryptoKit
import Observation

struct DuplicateGroup: Identifiable, Sendable {
    let id: String          // content hash
    let size: Int64         // size of ONE copy
    var files: [FoundFile]
    var wasted: Int64 { size * Int64(max(0, files.count - 1)) }
}

/// Finds byte-identical files: group by size → hash the first/last 64 KB → full SHA-256.
/// Only files that survive each cheaper step get the more expensive one, so it stays light.
enum DuplicateFinder {
    static func find(root: String, minSize: Int64, token: CancelToken, progress: @escaping @Sendable (String) -> Void) -> [DuplicateGroup] {
        var bySize: [Int64: [FoundFile]] = [:]
        var inodes = Set<UInt64>()
        var count = 0
        DiskWalker.walk(root, isCancelled: { token.isCancelled }) { e in
            if e.isDirectory { return FileScan.shouldSkip(e) ? .skip : .descend }
            guard e.logicalSize >= minSize, inodes.insert(e.inode).inserted else { return .descend }  // hard links aren't duplicates
            bySize[e.logicalSize, default: []].append(FoundFile(url: URL(fileURLWithPath: e.path), size: e.logicalSize, modified: e.modified, accessed: e.accessed))
            count += 1
            if count % 2000 == 0 { progress("Looked at \(count) files…") }
            return .descend
        }
        let candidates = bySize.filter { $0.value.count > 1 }
        var groups: [DuplicateGroup] = []
        var checked = 0
        let totalCandidates = candidates.values.reduce(0) { $0 + $1.count }
        for (size, files) in candidates {
            if token.isCancelled { break }
            var byQuick: [String: [FoundFile]] = [:]
            for f in files {
                checked += 1
                if checked % 50 == 0 { progress("Comparing \(checked) of \(totalCandidates) possible matches…") }
                if let q = quickHash(f.url, size: size) { byQuick[q, default: []].append(f) }
            }
            for (_, same) in byQuick where same.count > 1 {
                var byFull: [String: [FoundFile]] = [:]
                for f in same {
                    if token.isCancelled { break }
                    if let h = fullHash(f.url, size: size) { byFull[h, default: []].append(f) }
                }
                for (h, dupes) in byFull where dupes.count > 1 {
                    groups.append(DuplicateGroup(id: h, size: size, files: dupes))
                }
            }
        }
        return groups.sorted { $0.wasted > $1.wasted }
    }

    // Both hashes return nil unless every byte they need was read. Hashing the part that was read
    // could make two different files look identical, and the extra one is selected for the Trash.

    static func quickHash(_ url: URL, size: Int64) -> String? {
        let chunk: Int64 = 65_536
        guard size > chunk * 2 else { return hash(url, ranges: [0..<size]) }
        return hash(url, ranges: [0..<chunk, (size - chunk)..<size])
    }

    static func fullHash(_ url: URL, size: Int64) -> String? { hash(url, ranges: [0..<size]) }

    private static func hash(_ url: URL, ranges: [Range<Int64>]) -> String? {
        guard let h = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? h.close() }
        var hasher = SHA256()
        do {
            for range in ranges {
                try h.seek(toOffset: UInt64(range.lowerBound))
                var left = Int(range.count)
                while left > 0 {
                    let got = try autoreleasepool {
                        let data = try h.read(upToCount: min(left, 1 << 20)) ?? Data()
                        hasher.update(data: data)
                        return data.count
                    }
                    if got == 0 { return nil }  // shorter than it was during the scan
                    left -= got
                }
            }
        } catch { return nil }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// Which copy to keep: prefer files outside Downloads/Desktop/Trash, then the oldest (likely the original).
    static func preferredKeeper(_ files: [FoundFile]) -> FoundFile? {
        func penalty(_ f: FoundFile) -> Int {
            let p = f.url.path
            if p.contains("/Downloads/") { return 2 }
            if p.contains("/Desktop/") { return 1 }
            return 0
        }
        return files.min { (penalty($0), $0.modified) < (penalty($1), $1.modified) }
    }
}

@MainActor @Observable
final class DuplicatesModel {
    var groups: [DuplicateGroup] = []
    var selected: Set<String> = []
    var isScanning = false
    var status = ""
    var root: URL = .home
    var minSizeKB = 1024
    var lastResult: String?
    private var token = CancelToken()

    var wasted: Int64 { groups.reduce(0) { $0 + $1.wasted } }
    var selectedBytes: Int64 { groups.flatMap(\.files).filter { selected.contains($0.id) }.reduce(0) { $0 + $1.size } }

    func scan() async {
        token = CancelToken()
        let tok = token
        isScanning = true
        lastResult = nil
        status = "Listing files…"
        let root = root.path
        let minSize = Int64(minSizeKB) * 1024
        let result = await DiskWalker.background {
            DuplicateFinder.find(root: root, minSize: minSize, token: tok) { msg in
                Task { @MainActor [weak self] in self?.status = msg }
            }
        }
        groups = result
        autoSelect()
        isScanning = false
        status = ""
    }

    func cancel() { token.cancel() }

    /// Select every copy except the best one to keep in each group.
    func autoSelect() {
        selected = []
        for g in groups {
            let keep = DuplicateFinder.preferredKeeper(g.files)
            for f in g.files where f.id != keep?.id { selected.insert(f.id) }
        }
    }

    func isKeepingAll(_ g: DuplicateGroup) -> Bool { g.files.allSatisfy { selected.contains($0.id) } }

    func trashSelected() async {
        // Never delete every copy of something.
        let safeGroups = groups.filter { !isKeepingAll($0) }
        let items = safeGroups.flatMap(\.files).filter { selected.contains($0.id) }.map { (url: $0.url, size: $0.size) }
        let out = await DiskWalker.background { FileActions.moveToTrash(items, reason: "Duplicate file") }
        let gone = Set(items.map(\.url.path)).subtracting(out.failures.map(\.0.path))
        groups = groups.compactMap { g in
            var g = g
            g.files.removeAll { gone.contains($0.id) }
            return g.files.count > 1 ? g : nil
        }
        selected.subtract(gone)
        lastResult = "Moved \(out.removed) duplicate\(out.removed == 1 ? "" : "s") (\(Format.bytes(out.freed))) to the Trash."
    }
}
