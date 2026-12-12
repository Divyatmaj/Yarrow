import Foundation

/// Quick, cheap checks that turn into concrete recommendations on the Overview.
struct Insight: Identifiable, Sendable {
    let id: String
    let icon: String
    let title: String
    let detail: String
    var section: SidebarSection? = nil
}

enum Insights {
    static func gather() -> [Insight] {
        let fm = FileManager.default
        let home = URL.home
        var out: [Insight] = []

        // Code projects inside iCloud-synced Desktop/Documents — the classic cause of freezes with Xcode.
        let cloud = home.sub("Library/Mobile Documents/com~apple~CloudDocs")
        let syncedFolders = ["Desktop", "Documents"].filter { fm.fileExists(atPath: cloud.sub($0).path) }
        if !syncedFolders.isEmpty {
            var projects: [String] = []
            for folder in syncedFolders {
                DiskWalker.walk(home.sub(folder).path) { e in
                    guard e.isDirectory else { return .descend }
                    if e.depth > 4 { return .skip }
                    let name = (e.path as NSString).lastPathComponent
                    if name == "node_modules" || name == ".git" || name.hasSuffix(".xcodeproj") || name == "Pods" {
                        let project = name.hasSuffix(".xcodeproj")
                            ? ((e.path as NSString).deletingLastPathComponent as NSString).deletingLastPathComponent
                            : (e.path as NSString).deletingLastPathComponent
                        projects.append(Format.shortPath(URL(fileURLWithPath: project)))
                        return .skip
                    }
                    if DiskWalker.packageExtensions.contains((name as NSString).pathExtension) { return .skip }
                    return .descend
                }
            }
            let unique = Array(Set(projects)).sorted()
            if !unique.isEmpty {
                out.append(Insight(id: "icloudProjects", icon: "icloud.and.arrow.up",
                    title: "\(unique.count) code project\(unique.count == 1 ? " is" : "s are") syncing to iCloud",
                    detail: "Your \(syncedFolders.joined(separator: " and ")) sync to iCloud. Builds, node_modules and indexes in \(unique.prefix(3).joined(separator: ", ")) make iCloud and Spotlight churn — the usual reason a Mac freezes while Xcode is open. Move projects to a folder like ~/Projects.",
                    section: .health))
            }
        }

        // Docker's VM disk never shrinks on its own.
        let dockerRaw = home.sub("Library/Containers/com.docker.docker/Data/vms/0/data/Docker.raw")
        if fm.fileExists(atPath: dockerRaw.path) {
            let size = DiskWalker.size(of: dockerRaw.path)
            if size > 5_000_000_000 {
                out.append(Insight(id: "docker", icon: "shippingbox",
                    title: "Docker is using \(Format.bytes(size))",
                    detail: "Old images and build cache pile up inside Docker's disk. Run `docker system prune -a` (or Docker Desktop › Troubleshoot › Clean up) to reclaim it."))
            }
        }

        // Simulator runtimes
        let sims = home.sub("Library/Developer/CoreSimulator/Devices")
        if fm.fileExists(atPath: sims.path) {
            let size = DiskWalker.size(of: sims.path)
            if size > 10_000_000_000 {
                out.append(Insight(id: "sims", icon: "iphone",
                    title: "iOS simulators hold \(Format.bytes(size))",
                    detail: "Delete simulators you don't use in Xcode › Window › Devices and Simulators, or run `xcrun simctl delete unavailable`."))
            }
        }

        // Downloads clutter
        let downloads = home.sub("Downloads")
        let dsize = DiskWalker.size(of: downloads.path)
        if dsize > 5_000_000_000 {
            out.append(Insight(id: "downloads", icon: "arrow.down.circle",
                title: "Downloads folder is \(Format.bytes(dsize))",
                detail: "Sort it by size in Large & Old Files and clear out installers and videos you've finished with.",
                section: .largeFiles))
        }

        // Trash
        let trash = DiskWalker.size(of: home.sub(".Trash").path)
        if trash > 1_000_000_000 {
            out.append(Insight(id: "trash", icon: "trash", title: "\(Format.bytes(trash)) is sitting in the Trash",
                               detail: "Space isn't freed until the Trash is emptied.", section: .cleanup))
        }
        return out
    }
}
