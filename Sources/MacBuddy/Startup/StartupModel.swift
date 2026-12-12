import Foundation
import Observation

struct StartupItem: Identifiable, Hashable, Sendable {
    enum Scope: String { case user = "Just you", allUsers = "All users", system = "System-wide (root)" }
    var id: String { url.path }
    let url: URL
    let label: String
    let program: String?
    let runAtLoad: Bool
    let keepAlive: Bool
    let scope: Scope
    let programExists: Bool
    var vendor: String {
        let parts = label.split(separator: ".")
        return parts.count >= 2 ? String(parts[1]).capitalized : label
    }
    /// The program it would start is gone — an orphan from an app that was deleted.
    var isBroken: Bool { program != nil && !programExists }
}

@MainActor @Observable
final class StartupModel {
    var items: [StartupItem] = []
    var message: String?

    func load() async {
        items = await DiskWalker.background {
            var out: [StartupItem] = []
            let places: [(URL, StartupItem.Scope)] = [
                (URL.home.sub("Library/LaunchAgents"), .user),
                (URL(fileURLWithPath: "/Library/LaunchAgents"), .allUsers),
                (URL(fileURLWithPath: "/Library/LaunchDaemons"), .system),
            ]
            let fm = FileManager.default
            for (dir, scope) in places {
                for f in (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [] where f.pathExtension == "plist" {
                    guard let dict = NSDictionary(contentsOf: f) as? [String: Any] else { continue }
                    let program = (dict["Program"] as? String) ?? (dict["ProgramArguments"] as? [String])?.first
                    let keep: Bool = (dict["KeepAlive"] as? Bool) ?? (dict["KeepAlive"] is [String: Any])
                    out.append(StartupItem(
                        url: f, label: dict["Label"] as? String ?? f.deletingPathExtension().lastPathComponent,
                        program: program, runAtLoad: dict["RunAtLoad"] as? Bool ?? false, keepAlive: keep,
                        scope: scope, programExists: program.map { fm.fileExists(atPath: $0) } ?? true))
                }
            }
            return out.sorted { ($0.isBroken ? 0 : 1, $0.scope.rawValue, $0.label) < ($1.isBroken ? 0 : 1, $1.scope.rawValue, $1.label) }
        }
    }

    /// Stops a per-user agent and moves its plist to the Trash.
    func remove(_ item: StartupItem) async {
        guard item.scope == .user else { return }
        let uid = getuid()
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        p.arguments = ["bootout", "gui/\(uid)", item.url.path]
        try? p.run()
        p.waitUntilExit()
        let out = FileActions.moveToTrash([(item.url, 0)], reason: "Removed startup item \(item.label)")
        message = out.removed == 1 ? "Removed \(item.label). It won't start at login any more." : "Couldn't remove \(item.label)."
        await load()
    }
}
