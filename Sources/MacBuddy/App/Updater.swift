import SwiftUI
import UserNotifications
import YarrowCore

/// Looks for a newer release on GitHub and, when asked, installs it and reopens the app.
@MainActor @Observable
final class Updater {
    struct Release: Equatable {
        let version: String
        let page: URL
        /// Missing when the release has no signature; then it can only be installed by hand.
        let download: URL?
        let signature: URL?
    }
    enum Phase: Equatable { case idle, checking, upToDate, installing(String), failed(String) }

    static let current = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    private static let feed = DevHooks.value(after: "--update-feed").flatMap(URL.init(string:))
        ?? URL(string: "https://api.github.com/repos/Divyatmaj/Yarrow/releases/latest")!

    private(set) var release: Release?
    private(set) var phase: Phase = .idle
    private(set) var lastChecked: Date?
    /// Set by the app: a reason not to restart right now, such as a cleanup in progress.
    @ObservationIgnored var busyReason: () -> String? = { nil }
    @ObservationIgnored private var timer: Timer?

    var isInstalling: Bool { if case .installing = phase { true } else { false } }

    func start() {
        if Prefs.reopenAtLoginAfterUpdate {   // a new build can lose its place in Login Items
            Prefs.reopenAtLoginAfterUpdate = false
            if !LoginItem.isEnabled { LoginItem.set(true) }
        }
        guard Notifier.available else { return }
        let t = Timer(timeInterval: 6 * 3600, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkQuietly() }
        }
        t.tolerance = 600
        RunLoop.main.add(t, forMode: .common)
        timer = t
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { self.checkQuietly() }
    }

    private func checkQuietly() {
        guard Prefs.checksForUpdates else { return }
        Task { await check(quietly: true) }
    }

    func check(quietly: Bool = false) async {
        guard !isInstalling, phase != .checking else { return }
        if !quietly { phase = .checking }
        do {
            let found = try await Self.latest()
            lastChecked = Date()
            release = AppUpdate.isNewer(found.version, than: Self.current) ? found : nil
            if !quietly { phase = release == nil ? .upToDate : .idle } else if release != nil { phase = .idle }
            if quietly, release != nil, DevHooks.installsUpdate { await install(); return }
            if quietly, let release, Prefs.lastUpdateNotice != release.version {
                Prefs.lastUpdateNotice = release.version
                Notifier.postUpdate(release.version)
            }
        } catch {
            if !quietly { phase = .failed("Couldn't check for updates. \(error.localizedDescription)") }
        }
    }

    func install() async {
        guard let release, !isInstalling else { return }
        guard let download = release.download, let signature = release.signature else { NSWorkspace.shared.open(release.page); return }
        if let reason = busyReason() { phase = .failed(reason); return }
        do {
            phase = .installing("Downloading…")
            let zip = try await Self.fetch(download), sig = try await Self.fetch(signature)
            phase = .installing("Checking and installing…")
            let app = Bundle.main.bundleURL
            try await Task.detached { try Self.replace(app, with: zip, signature: sig, version: release.version) }.value
            // The download took a while, so make sure nothing important started meanwhile.
            while busyReason() != nil { phase = .installing("Waiting for the cleanup to finish…"); try await Task.sleep(for: .seconds(1)) }
            phase = .installing("Reopening…")
            Prefs.reopenAtLoginAfterUpdate = LoginItem.isEnabled
            try Self.reopenAfterQuit(app)
            NSApp.terminate(nil)
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    // MARK: steps

    private struct Problem: LocalizedError {
        let errorDescription: String?
        init(_ text: String) { errorDescription = text }
    }

    private struct Feed: Decodable {
        struct Asset: Decodable { let name: String; let browser_download_url: URL }
        let tag_name: String
        let html_url: URL
        let assets: [Asset]
    }

    private static func latest() async throws -> Release {
        let feed = try JSONDecoder().decode(Feed.self, from: await fetch(feed))
        let zip = feed.assets.first { $0.name.hasSuffix("-apple-silicon.zip") }
        let sig = zip.flatMap { z in feed.assets.first { $0.name == z.name + ".sig" } }
        return Release(version: AppUpdate.plain(feed.tag_name), page: feed.html_url,
                       download: sig == nil ? nil : zip?.browser_download_url, signature: sig?.browser_download_url)
    }

    private static func fetch(_ url: URL) async throws -> Data {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 60)
        request.setValue("Yarrow", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        if let code = (response as? HTTPURLResponse)?.statusCode, code != 200 { throw Problem("The server answered with error \(code).") }
        return data
    }

    /// Nothing from the download is opened before its signature has been checked, and the old app
    /// is only swapped out once the new one is unpacked and complete.
    nonisolated private static func replace(_ app: URL, with zip: Data, signature: Data, version: String) throws {
        guard AppUpdate.isAuthentic(zip, signature: signature) else {
            throw Problem("This download isn't signed by Yarrow's developers, so it wasn't installed.")
        }
        if app.path.contains("/AppTranslocation/") { throw Problem("Move Yarrow to the Applications folder first, then update.") }
        let fm = FileManager.default
        guard app.pathExtension == "app", fm.isWritableFile(atPath: app.deletingLastPathComponent().path) else {
            throw Problem("Yarrow can't change the folder it's in. Move it to Applications, or update from the release page.")
        }
        let work = try fm.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: app, create: true)
        defer { try? fm.removeItem(at: work) }
        let file = work.appendingPathComponent("update.zip"), out = work.appendingPathComponent("new")
        try zip.write(to: file)
        try run("/usr/bin/ditto", ["-x", "-k", file.path, out.path])
        let new = out.appendingPathComponent("Yarrow.app")
        let info = NSDictionary(contentsOf: new.appendingPathComponent("Contents/Info.plist"))
        guard info?["CFBundleIdentifier"] as? String == Bundle.main.bundleIdentifier,
              info?["CFBundleShortVersionString"] as? String == version else { throw Problem("The download isn't the version it claims to be.") }
        try run("/usr/bin/codesign", ["--verify", "--deep", "--strict", new.path])
        _ = try fm.replaceItemAt(app, withItemAt: new)
    }

    nonisolated private static func run(_ tool: String, _ arguments: [String]) throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = arguments
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try p.run()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { throw Problem("The download couldn't be unpacked properly. Nothing was changed.") }
    }

    private static func reopenAfterQuit(_ app: URL) throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "while kill -0 \"$1\" 2>/dev/null; do sleep 0.2; done; exec open -n \"$2\"", "sh",
                       String(ProcessInfo.processInfo.processIdentifier), app.path]
        try p.run()
    }
}

/// Shown in the sidebar and the menu bar panel when there's something to install.
struct UpdateCard: View {
    @Environment(Updater.self) private var updater

    var body: some View {
        if let release = updater.release {
            VStack(alignment: .leading, spacing: Space.s) {
                Text("Yarrow \(release.version) is available").font(.callout.weight(.semibold))
                switch updater.phase {
                case .installing(let step):
                    HStack(spacing: 6) { ProgressView().controlSize(.small); Text(step).font(.caption).foregroundStyle(.secondary) }
                default:
                    if case .failed(let why) = updater.phase {
                        Text(why).font(.caption).foregroundStyle(Color.warning).fixedSize(horizontal: false, vertical: true)
                    }
                    HStack(spacing: Space.m) {
                        Button(release.download == nil ? "View release" : "Update now") { Task { await updater.install() } }.buttonStyle(.primary)
                        if release.download != nil { Button("What's new") { NSWorkspace.shared.open(release.page) }.buttonStyle(.quiet).font(.callout) }
                    }
                    .controlSize(.small)
                }
            }
            .padding(Space.m)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Radius.card).fill(Color.accentFill.opacity(0.12)))
        }
    }
}

/// The Updates part of Settings.
struct UpdateSettings: View {
    @Environment(Updater.self) private var updater
    @ViewState private var automatic = Prefs.checksForUpdates

    var body: some View {
        Section("Updates") {
            LabeledContent("Version", value: Updater.current)
            Toggle("Check for updates automatically", isOn: $automatic)
                .onChange(of: automatic) { Prefs.checksForUpdates = automatic }
            if updater.release != nil {
                UpdateCard()
            } else {
                HStack {
                    Button("Check now") { Task { await updater.check() } }.disabled(updater.phase == .checking)
                    switch updater.phase {
                    case .checking: ProgressView().controlSize(.small)
                    case .upToDate: Text("You have the newest version.").foregroundStyle(.secondary)
                    case .failed(let why): Notice(kind: .warning, text: why).font(.caption)
                    default: EmptyView()
                    }
                }
            }
            Text("Yarrow asks GitHub for the newest release every few hours. GitHub sees your IP address, and nothing about your Mac is sent.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

extension Notifier {
    static let updateID = "update", updateAction = "update.install"

    static func postUpdate(_ version: String) {
        guard available else { return }
        let content = UNMutableNotificationContent()
        content.title = "Yarrow \(version) is available"
        content.body = "Update now and Yarrow will reopen by itself."
        content.categoryIdentifier = updateID
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: updateID, content: content, trigger: nil))
    }
}

extension AppDelegate: UNUserNotificationCenterDelegate {
    func listenForUpdateClicks() {
        guard Notifier.available else { return }
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.setNotificationCategories([UNNotificationCategory(
            identifier: Notifier.updateID,
            actions: [UNNotificationAction(identifier: Notifier.updateAction, title: "Update now")],
            intentIdentifiers: [])])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        notification.request.identifier == Notifier.updateID ? [.banner, .list] : []
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard response.notification.request.identifier == Notifier.updateID else { return }
        let install = response.actionIdentifier == Notifier.updateAction
        await MainActor.run {
            store.showMain()
            Task {
                if store.updater.release == nil { await store.updater.check() }   // clicked after a restart
                if install { await store.updater.install() }
            }
        }
    }
}
