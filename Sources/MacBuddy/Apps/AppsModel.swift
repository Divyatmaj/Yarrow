import AppKit
import Observation

struct InstalledApp: Identifiable, Hashable, Sendable {
    var id: String { url.path }
    let url: URL
    let name: String
    let bundleID: String?
    let version: String?
    let size: Int64
    let lastUsed: Date?
    var isApple: Bool { bundleID?.hasPrefix("com.apple.") ?? false }
}

struct Leftover: Identifiable, Hashable, Sendable {
    var id: String { url.path }
    let url: URL
    let size: Int64
}

@MainActor @Observable
final class AppsModel {
    var apps: [InstalledApp] = []
    var isScanning = false
    var onlyUnused = false
    var unusedDays = 90
    var uninstalling: InstalledApp?
    var leftovers: [Leftover] = []
    var leftoverSelection: Set<String> = []
    var loadingLeftovers = false
    var message: String?

    var visible: [InstalledApp] {
        let cutoff = Date().addingTimeInterval(-Double(unusedDays) * 86_400)
        return apps.filter { !onlyUnused || ($0.lastUsed.map { $0 < cutoff } ?? false) }
    }

    func scan() async {
        isScanning = true
        let found: [InstalledApp] = await DiskWalker.background {
            let fm = FileManager.default
            var urls: [URL] = []
            for dir in [URL(fileURLWithPath: "/Applications"), URL.home.sub("Applications")] {
                for u in (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [] {
                    if u.pathExtension == "app" { urls.append(u) }
                    else if (try? u.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
                        urls += ((try? fm.contentsOfDirectory(at: u, includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == "app" }
                    }
                }
            }
            return urls.map { u in
                let b = Bundle(url: u)
                let name = (b?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
                    ?? (b?.object(forInfoDictionaryKey: "CFBundleName") as? String)
                    ?? u.deletingPathExtension().lastPathComponent
                let lastUsed = NSMetadataItem(url: u)?.value(forAttribute: "kMDItemLastUsedDate") as? Date
                return InstalledApp(url: u, name: name, bundleID: b?.bundleIdentifier,
                                    version: b?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
                                    size: DiskWalker.size(of: u.path), lastUsed: lastUsed)
            }.sorted { $0.size > $1.size }
        }
        apps = found
        isScanning = false
    }

    /// Finds the support files an app leaves behind in ~/Library.
    func prepareUninstall(_ app: InstalledApp) async {
        uninstalling = app
        leftovers = []
        loadingLeftovers = true
        let found: [Leftover] = await DiskWalker.background { Self.findLeftovers(for: app) }
        leftovers = found
        leftoverSelection = Set(found.map(\.id))
        loadingLeftovers = false
    }

    nonisolated static func findLeftovers(for app: InstalledApp) -> [Leftover] {
        let fm = FileManager.default
        let lib = URL.home.sub("Library")
        var keys = [app.name, app.url.deletingPathExtension().lastPathComponent]
        if let id = app.bundleID { keys.append(id) }
        keys = Array(Set(keys.filter { $0.count >= 3 }))
        let places = ["Application Support", "Caches", "Preferences", "Containers", "Group Containers",
                      "Saved Application State", "Logs", "HTTPStorages", "WebKit", "LaunchAgents",
                      "Application Scripts", "Cookies"]
        var out: [Leftover] = []
        for place in places {
            let dir = lib.sub(place)
            for child in (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [] {
                let name = child.lastPathComponent
                let match = keys.contains { key in
                    name == key || name.hasPrefix(key + ".") || name.hasSuffix("." + key) || (key.contains(".") && name.contains(key))
                }
                if match { out.append(Leftover(url: child, size: DiskWalker.size(of: child.path))) }
            }
        }
        return out.sorted { $0.size > $1.size }
    }

    func confirmUninstall() async {
        guard let app = uninstalling else { return }
        if let running = NSWorkspace.shared.runningApplications.first(where: { $0.bundleURL == app.url }) {
            running.terminate()
            try? await Task.sleep(for: .seconds(1.5))
        }
        let items = [(url: app.url, size: app.size)]
            + leftovers.filter { leftoverSelection.contains($0.id) }.map { (url: $0.url, size: $0.size) }
        let out = await DiskWalker.background { FileActions.moveToTrash(items, reason: "Uninstalled \(app.name)") }
        if out.failures.contains(where: { $0.0 == app.url }) {
            message = "\(app.name) is protected (installed by an admin or the App Store). Drag it to the Trash in Finder and enter your password; its leftovers were removed."
        } else {
            message = "Uninstalled \(app.name) and freed \(Format.bytes(out.freed)). Everything is in the Trash if you change your mind."
            apps.removeAll { $0.id == app.id }
        }
        uninstalling = nil
    }
}
