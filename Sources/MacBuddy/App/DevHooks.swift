import SwiftUI

/// Launch arguments used for testing and screenshots:
///   --section <name>         open on a given sidebar section (e.g. health, cleanup)
///   --render-menu <file.png> after a few samples, render the menu bar panel to an image
///   --render-all <dir>       run every scan, then render every screen to <dir>/<section>.png and quit
///                            in dark mode, or light with --light (works even when the display is asleep; deletes nothing)
enum DevHooks {
    static var rendering: Bool { args.contains("--render-all") || args.contains("--render-menu") }
    /// --install-update installs a found update without a click, for testing with --update-feed <url>.
    static var installsUpdate: Bool { args.contains("--install-update") }
    static var args: [String] { CommandLine.arguments }
    static var active: Bool { args.contains("--section") || args.contains("--render-menu") || args.contains("--render-all") }

    static func value(after flag: String) -> String? {
        guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
        return args[i + 1]
    }

    @MainActor static func apply(_ store: AppStore) {
        if let s = value(after: "--section"), let section = SidebarSection(rawValue: s) { store.section = section }
        if let dir = value(after: "--render-all") { Task { await renderAll(store, to: URL(fileURLWithPath: dir)) } }
        if let out = value(after: "--render-menu") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 12) {
                let view = MenuBarPanel()
                    .environment(store.monitor)
                    .environment(store.updater)
                    .environment(store)
                    .background(Color(nsColor: .windowBackgroundColor))
                    .environment(\.colorScheme, .dark)
                let r = ImageRenderer(content: view)
                r.scale = 2
                if let img = r.nsImage, let tiff = img.tiffRepresentation,
                   let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
                    try? png.write(to: URL(fileURLWithPath: out))
                }
            }
        }
    }

    @MainActor static func renderAll(_ store: AppStore, to dir: URL) async {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let t0 = Date()
        func log(_ m: String) { print(String(format: "[%5.1fs] ", Date().timeIntervalSince(t0)) + m); fflush(stdout) }
        log("scanning…")
        if args.contains("--update-feed") { await store.updater.check(); log("update: \(store.updater.release?.version ?? "none"), \(store.updater.phase)") }
        async let c: Void = store.cleanup.scan()
        async let a: Void = store.apps.scan()
        async let l: Void = store.largeFiles.scan()
        async let s: Void = store.startup.load()
        store.duplicates.root = URL.home.sub("Downloads")
        async let d: Void = store.duplicates.scan()
        async let e: Void = store.explorer.load()
        _ = await (c, a, l, s, d, e)
        log("scans done: cleanup \(Format.bytes(store.cleanup.totalBytes)) in \(store.cleanup.categories.count) groups, \(store.apps.apps.count) apps, \(store.largeFiles.files.count) large files, \(store.duplicates.groups.count) duplicate groups (\(Format.bytes(store.duplicates.wasted))), \(store.startup.items.count) startup items")
        try? await Task.sleep(for: .seconds(max(0, 20 - Date().timeIntervalSince(t0))))  // let the monitor collect samples
        let light = args.contains("--light")
        NSApp.appearance = NSAppearance(named: light ? .aqua : .darkAqua)
        for section in SidebarSection.allCases {
            store.section = section
            if section == .activity { store.activity.open = ["Finder"] }  // show one app's processes
            let root = RootView()
                .background(Color(nsColor: .windowBackgroundColor))
                .environment(store.monitor).environment(store.cleanup).environment(store.updater).environment(store)
                .environment(\.colorScheme, light ? .light : .dark)
            let host = NSHostingView(rootView: root)
            host.frame = NSRect(x: 0, y: 0, width: 1180, height: 760)
            let win = NSWindow(contentRect: host.frame, styleMask: [.titled], backing: .buffered, defer: false)
            win.appearance = NSAppearance(named: light ? .aqua : .darkAqua)
            win.contentView = host
            win.setFrameOrigin(NSPoint(x: -20000, y: -20000))
            win.orderFrontRegardless()
            try? await Task.sleep(for: .seconds(section == .overview ? 6 : 2.5))
            if store.section != section { log("page changed to \(store.section.rawValue) while rendering \(section.rawValue)"); store.section = section; try? await Task.sleep(for: .seconds(2.5)) }
            host.layoutSubtreeIfNeeded()
            if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
                host.cacheDisplay(in: host.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("\(section.rawValue).png"))
            }
            win.orderOut(nil)
            log("rendered \(section.rawValue)")
        }
        exit(0)
    }
}
