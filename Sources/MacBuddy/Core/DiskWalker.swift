import Foundation
import Darwin

/// Low-level, allocation-light file tree walking built on fts(3).
/// All walks run at background QoS so they land on the efficiency cores and get
/// throttled disk I/O — scanning should never be the reason the Mac gets warm.
enum DiskWalker {
    struct Entry {
        let path: String
        let isDirectory: Bool
        let size: Int64          // allocated bytes on disk
        let logicalSize: Int64   // st_size
        let modified: Date
        let accessed: Date
        let depth: Int
        let inode: UInt64
    }

    enum Decision { case descend, skip, stop }

    /// Folders that are bundles/opaque blobs: we size them but don't treat their insides as user files.
    static let packageExtensions: Set<String> = [
        "app", "bundle", "framework", "photoslibrary", "musiclibrary", "tvlibrary",
        "xcarchive", "plugin", "kext", "appex", "xpc", "photolibrary", "fcpbundle",
        "logicx", "imovielibrary", "sparsebundle", "lrlibrary", "xcframework"
    ]

    /// Walks `root`. `visit` is called for every file and directory (pre-order for dirs);
    /// return `.skip` for a directory to avoid descending into it.
    static func walk(_ root: String,
                     crossDevices: Bool = false,
                     isCancelled: () -> Bool = { false },
                     visit: (Entry) -> Decision) {
        var options = FTS_PHYSICAL | FTS_NOCHDIR
        if !crossDevices { options |= FTS_XDEV }
        root.withCString { cRoot in
            guard let dup = strdup(cRoot) else { return }
            defer { free(dup) }
            var argv: [UnsafeMutablePointer<CChar>?] = [dup, nil]
            guard let fts = fts_open(&argv, options, nil) else { return }
            defer { fts_close(fts) }
            var counter = 0
            while let ent = fts_read(fts) {
                counter += 1
                if counter & 0x3FF == 0, isCancelled() { return }
                let info = Int32(ent.pointee.fts_info)
                let isDir: Bool
                switch info {
                case FTS_D: isDir = true
                case FTS_F, FTS_SL, FTS_SLNONE, FTS_DEFAULT: isDir = false
                default: continue // FTS_DP (post-order), errors, unreadable dirs
                }
                guard let st = ent.pointee.fts_statp?.pointee else { continue }
                let entry = Entry(
                    path: String(cString: ent.pointee.fts_path),
                    isDirectory: isDir,
                    size: Int64(st.st_blocks) * 512,
                    logicalSize: Int64(st.st_size),
                    modified: Date(timeIntervalSince1970: TimeInterval(st.st_mtimespec.tv_sec)),
                    accessed: Date(timeIntervalSince1970: TimeInterval(st.st_atimespec.tv_sec)),
                    depth: Int(ent.pointee.fts_level),
                    inode: UInt64(st.st_ino)
                )
                switch visit(entry) {
                case .descend: break
                case .skip: if isDir { fts_set(fts, ent, FTS_SKIP) }
                case .stop: return
                }
            }
        }
    }

    /// Total allocated size of a file or folder (folders are summed recursively).
    static func size(of path: String, isCancelled: () -> Bool = { false }) -> Int64 {
        var total: Int64 = 0
        walk(path, isCancelled: isCancelled) { e in
            if !e.isDirectory { total += e.size }
            return .descend
        }
        return total
    }

    static func size(of url: URL) -> Int64 { size(of: url.path) }

    /// Runs `work` off the main thread at a QoS that keeps the machine cool.
    static func background<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { cont in
            DispatchQueue.global(qos: Prefs.gentleScanning ? .background : .utility).async {
                cont.resume(returning: work())
            }
        }
    }
}

/// A thread-safe cancellation flag shared between UI and background walkers.
final class CancelToken: @unchecked Sendable {
    private let lock = NSLock()
    private var _cancelled = false
    var isCancelled: Bool { lock.lock(); defer { lock.unlock() }; return _cancelled }
    func cancel() { lock.lock(); _cancelled = true; lock.unlock() }
}
