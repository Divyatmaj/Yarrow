import Foundation
import Observation

@MainActor @Observable
final class LargeFilesModel {
    var files: [FoundFile] = []
    var selected: Set<String> = []
    var isScanning = false
    var scannedCount = 0
    var minSizeMB = Prefs.largeFileThresholdMB
    var onlyStale = false
    var staleDays = Prefs.staleDays
    var lastResult: String?
    private var token = CancelToken()

    var visible: [FoundFile] {
        let cutoff = Date().addingTimeInterval(-Double(staleDays) * 86_400)
        return files.filter { $0.size >= Int64(minSizeMB) * 1_048_576 && (!onlyStale || $0.lastUsed < cutoff) }
    }
    var selectedBytes: Int64 { files.filter { selected.contains($0.id) }.reduce(0) { $0 + $1.size } }

    func scan() async {
        token = CancelToken()
        let tok = token
        isScanning = true
        lastResult = nil
        Prefs.largeFileThresholdMB = minSizeMB
        let floor = Int64(min(minSizeMB, 50)) * 1_048_576  // collect from 50 MB so the slider can go lower without rescanning
        let found: [FoundFile] = await DiskWalker.background {
            var out: [FoundFile] = []
            DiskWalker.walk(URL.home.path, isCancelled: { tok.isCancelled }) { e in
                if e.isDirectory { return FileScan.shouldSkip(e) ? .skip : .descend }
                if e.size >= floor {
                    out.append(FoundFile(url: URL(fileURLWithPath: e.path), size: e.size, modified: e.modified, accessed: e.accessed))
                }
                return .descend
            }
            return out.sorted { $0.size > $1.size }
        }
        files = found
        selected = []
        isScanning = false
    }

    func cancel() { token.cancel() }

    func trashSelected() async {
        let items = files.filter { selected.contains($0.id) }.map { (url: $0.url, size: $0.size) }
        let out = await DiskWalker.background { FileActions.moveToTrash(items, reason: "Large & old files") }
        let gone = Set(items.map(\.url.path)).subtracting(out.failures.map(\.0.path))
        files.removeAll { gone.contains($0.id) }
        selected.subtract(gone)
        lastResult = "Moved \(out.removed) file\(out.removed == 1 ? "" : "s") (\(Format.bytes(out.freed))) to the Trash."
            + (out.failures.isEmpty ? "" : " \(out.failures.count) couldn't be moved.")
    }
}
