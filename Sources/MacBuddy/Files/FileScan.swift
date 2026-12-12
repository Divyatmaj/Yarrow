import Foundation

/// Shared rules for which user folders the file finders look through.
enum FileScan {
    static let skipTopLevel: Set<String> = ["Library", ".Trash", "Applications"]
    static let skipNames: Set<String> = ["node_modules", ".git", ".build", "DerivedData", "Pods", ".venv", "venv", "__pycache__", ".gradle"]

    /// Decide whether to descend into a directory while scanning user files.
    static func shouldSkip(_ e: DiskWalker.Entry, rootDepthNames: Bool = true) -> Bool {
        let name = (e.path as NSString).lastPathComponent
        if e.depth == 1 && skipTopLevel.contains(name) { return true }
        if e.depth > 0 && name.hasPrefix(".") { return true }
        if skipNames.contains(name) { return true }
        if DiskWalker.packageExtensions.contains((name as NSString).pathExtension.lowercased()) { return true }
        return false
    }
}

struct FoundFile: Identifiable, Hashable, Sendable {
    var id: String { url.path }
    let url: URL
    let size: Int64
    let modified: Date
    let accessed: Date
    var lastUsed: Date { max(modified, accessed) }
    var name: String { url.lastPathComponent }
    var kind: String {
        let ext = url.pathExtension.lowercased()
        switch ext {
        case "mov", "mp4", "m4v", "mkv", "avi", "webm": return "Video"
        case "dmg", "pkg", "iso", "xip": return "Installer"
        case "zip", "tar", "gz", "rar", "7z", "tgz": return "Archive"
        case "jpg", "jpeg", "png", "heic", "raw", "cr2", "arw", "tiff", "psd": return "Image"
        case "mp3", "wav", "aiff", "flac", "m4a": return "Audio"
        case "pdf", "docx", "pptx", "xlsx", "key", "pages", "numbers": return "Document"
        case "raw", "img", "qcow2", "vdi", "vmdk": return "Disk image"
        case "csv", "parquet", "json", "db", "sqlite", "duckdb": return "Data"
        default: return ext.isEmpty ? "File" : ext.uppercased()
        }
    }
}
