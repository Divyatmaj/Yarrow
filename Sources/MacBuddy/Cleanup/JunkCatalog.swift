import AppKit

enum Safety: String, Codable {
    case safe     // regenerated automatically; nothing personal
    case review   // probably unneeded, but glance at it first

    var label: String { self == .safe ? "Safe" : "Review" }
}

/// A rule describing one kind of reclaimable space and how to find it.
struct JunkRule: Sendable {
    let id: String
    let title: String
    let detail: String
    let icon: String
    let safety: Safety
    var permanent = false          // true only for things that can't go to the Trash
    var preselected = true
    let resolve: @Sendable (_ ctx: ScanContext) -> [URL]
}

struct ScanContext: Sendable {
    let runningBundleIDs: Set<String>
    let token: CancelToken
}

enum JunkCatalog {
    static let home = URL.home
    static let fm = FileManager.default

    // MARK: helpers

    static func children(_ dir: URL, olderThanDays: Int? = nil, where keep: (URL) -> Bool = { _ in true }) -> [URL] {
        guard let list = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey], options: []) else { return [] }
        let cutoff = olderThanDays.map { Date().addingTimeInterval(-Double($0) * 86_400) }
        return list.filter { url in
            guard keep(url) else { return false }
            guard url.lastPathComponent != ".DS_Store", url.lastPathComponent != ".localized" else { return false }
            if let cutoff {
                let m = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
                return m < cutoff
            }
            return true
        }
    }

    static func existing(_ paths: [String]) -> [URL] {
        paths.map { home.sub($0) }.filter { fm.fileExists(atPath: $0.path) }
    }

    /// Cache folders claimed by a more specific rule, so they're not counted twice.
    static let devCacheNames: Set<String> = [
        "Homebrew", "pip", "Yarn", "CocoaPods", "org.swift.swiftpm", "com.apple.dt.Xcode",
        "node-gyp", "ms-playwright", "pnpm", "uv", "bun", "electron", "ReactNative", "cargo-xwin", "dotslash"
    ]

    // MARK: rules (order matters: earlier rules win when paths overlap)

    static let rules: [JunkRule] = [
        JunkRule(id: "xcode", title: "Xcode build data",
                 detail: "DerivedData, simulator caches, SwiftUI previews and device symbol files. Xcode recreates all of it on the next build (first build will just be slower).",
                 icon: "hammer", safety: .safe) { _ in
            var urls: [URL] = []
            urls += children(home.sub("Library/Developer/Xcode/DerivedData"))
            urls += existing(["Library/Developer/CoreSimulator/Caches",
                              "Library/Developer/Xcode/UserData/Previews",
                              "Library/Caches/com.apple.dt.Xcode"])
            for os in ["iOS", "watchOS", "tvOS", "visionOS"] {
                urls += children(home.sub("Library/Developer/Xcode/\(os) DeviceSupport"))
            }
            return urls
        },
        JunkRule(id: "xcodeArchives", title: "Old Xcode archives",
                 detail: "App builds you archived more than 60 days ago. Only keep them if you need to symbolicate old crash reports.",
                 icon: "archivebox", safety: .review, preselected: false) { _ in
            children(home.sub("Library/Developer/Xcode/Archives"), olderThanDays: 60)
        },
        JunkRule(id: "devCaches", title: "Developer package caches",
                 detail: "Download caches for npm, Yarn, pnpm, pip, uv, Homebrew, CocoaPods, Gradle, Cargo, Go, Bun, SwiftPM, Electron and React Native. Packages are re-downloaded when a project needs them.",
                 icon: "shippingbox", safety: .safe) { _ in
            existing([".npm/_cacache", "Library/Caches/Yarn", "Library/pnpm/store", "Library/Caches/pnpm",
                      "Library/Caches/pip", ".cache/pip", ".cache/uv", "Library/Caches/uv",
                      "Library/Caches/Homebrew", "Library/Caches/CocoaPods", ".gradle/caches",
                      ".cargo/registry/cache", "go/pkg/mod/cache/download", ".bun/install/cache",
                      "Library/Caches/org.swift.swiftpm", "Library/Caches/node-gyp", "Library/Caches/ms-playwright",
                      "Library/Caches/electron", "Library/Caches/ReactNative", "Library/Caches/cargo-xwin", "Library/Caches/dotslash"])
        },
        JunkRule(id: "nodeModules", title: "node_modules in idle projects",
                 detail: "Dependency folders inside JavaScript projects you haven't touched for 30+ days. Run `npm install` to bring them back when you return to a project.",
                 icon: "cube.box", safety: .review) { ctx in
            StaleProjects.findIdleNodeModules(olderThanDays: 30, token: ctx.token)
        },
        JunkRule(id: "appCaches", title: "App caches",
                 detail: "Temporary files apps keep to load faster. Apps rebuild them as needed. Caches of apps that are open right now, and of macOS itself, are left alone.",
                 icon: "internaldrive", safety: .safe) { ctx in
            children(home.sub("Library/Caches")) { url in
                let name = url.lastPathComponent
                if name.hasPrefix("com.apple.") || name == "CloudKit" || name == "FamilyCircle" { return false }
                if devCacheNames.contains(name) { return false }
                if ctx.runningBundleIDs.contains(name) { return false }
                if name == Bundle.main.bundleIdentifier { return false }
                return true
            }
        },
        JunkRule(id: "logs", title: "Old logs & crash reports",
                 detail: "Log files and diagnostic reports older than 14 days. Useful only for debugging past problems.",
                 icon: "doc.text.magnifyingglass", safety: .safe) { _ in
            children(home.sub("Library/Logs"), olderThanDays: 14) { $0.lastPathComponent != "DiagnosticReports" }
            + children(home.sub("Library/Logs/DiagnosticReports"), olderThanDays: 14)
        },
        JunkRule(id: "installers", title: "Old installers & disk images",
                 detail: "DMG, PKG, ISO, XIP and ZIP files in Downloads and Desktop older than 14 days — usually already installed.",
                 icon: "opticaldiscdrive", safety: .review) { _ in
            let exts: Set<String> = ["dmg", "pkg", "iso", "xip", "zip", "mpkg"]
            return ["Downloads", "Desktop"].flatMap { folder in
                children(home.sub(folder), olderThanDays: 14) { exts.contains($0.pathExtension.lowercased()) }
            }
        },
        JunkRule(id: "mail", title: "Mail downloads",
                 detail: "Copies of attachments you opened from Apple Mail. The originals stay in your mailbox.",
                 icon: "envelope", safety: .safe) { _ in
            children(home.sub("Library/Containers/com.apple.mail/Data/Library/Mail Downloads"))
        },
        JunkRule(id: "iosBackups", title: "iPhone & iPad backups",
                 detail: "Local device backups made by Finder. Delete old ones if you back up to iCloud instead.",
                 icon: "iphone", safety: .review, preselected: false) { _ in
            children(home.sub("Library/Application Support/MobileSync/Backup"))
        },
        JunkRule(id: "trash", title: "Trash",
                 detail: "Items already in your Trash. Emptying it is permanent.",
                 icon: "trash", safety: .review, permanent: true, preselected: false) { _ in
            children(home.sub(".Trash"))
        },
    ]
}

/// Finds dependency folders in projects that haven't been worked on in a while.
enum StaleProjects {
    static let skipDirs: Set<String> = ["Library", "Applications", "Pictures", "Music", "Movies", ".Trash"]

    static func findIdleNodeModules(olderThanDays days: Int, token: CancelToken) -> [URL] {
        let cutoff = Date().addingTimeInterval(-Double(days) * 86_400)
        let homePath = URL.home.path
        var found: [URL] = []
        DiskWalker.walk(homePath, isCancelled: { token.isCancelled }) { e in
            guard e.isDirectory else { return .descend }
            if e.depth > 7 { return .skip }
            let name = (e.path as NSString).lastPathComponent
            if e.depth == 1 && skipDirs.contains(name) { return .skip }
            if e.depth > 0 && name.hasPrefix(".") { return .skip }
            if DiskWalker.packageExtensions.contains((name as NSString).pathExtension) { return .skip }
            if name == "node_modules" {
                let project = (e.path as NSString).deletingLastPathComponent
                if lastActivity(inProject: project) < cutoff { found.append(URL(fileURLWithPath: e.path)) }
                return .skip
            }
            return .descend
        }
        return found
    }

    /// Most recent modification among a project's own top-level files (ignoring node_modules).
    static func lastActivity(inProject path: String) -> Date {
        let fm = FileManager.default
        var latest = Date.distantPast
        for name in (try? fm.contentsOfDirectory(atPath: path)) ?? [] where name != "node_modules" {
            if let attrs = try? fm.attributesOfItem(atPath: path + "/" + name),
               let m = attrs[.modificationDate] as? Date, m > latest { latest = m }
        }
        return latest
    }
}
