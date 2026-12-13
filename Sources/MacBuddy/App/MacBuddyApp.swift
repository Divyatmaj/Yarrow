import SwiftUI

@main
struct MacBuddyApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        Window("Yarrow", id: "main") {
            RootView()
                .tint(.brandRed)
                .environment(delegate.store.monitor)
                .environment(delegate.store.cleanup)
                .environment(delegate.store)
                .frame(minWidth: 980, minHeight: 640)
        }
        .defaultSize(width: 1180, height: 760)

        MenuBarExtra {
            MenuBarPanel()
                .tint(.brandRed)
                .environment(delegate.store.monitor)
                .environment(delegate.store)
        } label: {
            MenuBarLabel()
                .environment(delegate.store.monitor)
                .environment(delegate.store)
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView()
                .environment(delegate.store.monitor)
                .environment(delegate.store)
        }
    }
}

/// Owns every long-lived model so the menu bar keeps working when the window is closed.
@MainActor @Observable
final class AppStore {
    let monitor = MonitorModel()
    let cleanup = CleanupModel()
    let explorer = ExplorerModel()
    let largeFiles = LargeFilesModel()
    let duplicates = DuplicatesModel()
    let apps = AppsModel()
    let startup = StartupModel()
    let activity = ActivityModel()
    let hardware = HardwareModel()
    var section: SidebarSection = .overview
    var autoDiagnose = false
    var showCPUInMenuBar = Prefs.menuBarShowsCPU
    /// Set by a view that has SwiftUI's openWindow action (the window may not exist yet).
    var openWindowAction: (() -> Void)?

    /// Brings the main window forward (re-creating it if it was closed) and shows the Dock icon.
    func showMain(_ section: SidebarSection? = nil) {
        if let section { self.section = section }
        NSApp.setActivationPolicy(.regular)
        if let w = NSApp.windows.first(where: { isMainWindow($0) }) {
            w.makeKeyAndOrderFront(nil)
        } else {
            openWindowAction?()
        }
        NSApp.activate()
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    @MainActor let store = AppStore()

    func applicationWillFinishLaunching(_ notification: Notification) { SelfTest.runIfRequested() }

    @MainActor func applicationDidFinishLaunching(_ notification: Notification) {
        store.monitor.start()
        HotKey.handler = { [store] in store.showMain() }
        HotKey.register()

        // First run: start with the Mac, like a proper menu bar utility.
        if !Prefs.didOfferLoginItem, Bundle.main.bundlePath.hasPrefix("/Applications") {
            LoginItem.set(true)
            Prefs.didOfferLoginItem = true
        }

        DevHooks.apply(store)

        if LoginItem.launchedAtLogin && !DevHooks.active {
            // Live quietly in the menu bar; the window opens from there or with the hotkey.
            DispatchQueue.main.async {
                NSApp.windows.first { isMainWindow($0) }?.close()
                NSApp.setActivationPolicy(.accessory)
            }
        } else {
            NSApp.setActivationPolicy(.regular)
            NSApp.activate()
        }

        // When the window closes, drop the Dock icon but keep running in the menu bar.
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: nil, queue: .main) { note in
            guard let w = note.object as? NSWindow, isMainWindow(w) else { return }
            DispatchQueue.main.async { NSApp.setActivationPolicy(.accessory) }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

enum SidebarSection: String, CaseIterable, Identifiable {
    case overview, cleanup, explorer, largeFiles, duplicates, apps, startup, health, activity, hardware, history
    var id: String { rawValue }

    var title: String {
        switch self {
        case .overview: "Overview"
        case .cleanup: "Smart Cleanup"
        case .explorer: "Space Explorer"
        case .largeFiles: "Large & Old Files"
        case .duplicates: "Duplicates"
        case .apps: "Apps"
        case .startup: "Startup Items"
        case .health: "Health & Heat"
        case .activity: "Activity"
        case .hardware: "Hardware"
        case .history: "Cleanup History"
        }
    }

    var icon: String {
        switch self {
        case .overview: "gauge.with.dots.needle.50percent"
        case .cleanup: "sparkles"
        case .explorer: "chart.pie"
        case .largeFiles: "doc.badge.clock"
        case .duplicates: "square.on.square"
        case .apps: "app.badge"
        case .startup: "power"
        case .health: "thermometer.medium"
        case .activity: "waveform.path.ecg"
        case .hardware: "cpu"
        case .history: "clock.arrow.circlepath"
        }
    }
}

struct RootView: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        @Bindable var store = store
        NavigationSplitView {
            List(selection: $store.section) {
                HStack(spacing: 10) {
                    SpiderMark().scaleEffect(0.34).frame(width: 34, height: 34)
                    Text("Yarrow").font(.title3.weight(.bold))
                }
                .padding(.vertical, 4)
                .selectionDisabled()
                Section("Storage") {
                    ForEach([SidebarSection.overview, .cleanup, .explorer, .largeFiles, .duplicates, .apps]) { s in
                        Label(s.title, systemImage: s.icon).tag(s)
                    }
                }
                Section("Performance") {
                    ForEach([SidebarSection.activity, .health, .hardware, .startup, .history]) { s in
                        Label(s.title, systemImage: s.icon).tag(s)
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: 200, ideal: 220)
        } detail: {
            switch store.section {
            case .overview: OverviewView()
            case .cleanup: CleanupView()
            case .explorer: ExplorerView().environment(store.explorer)
            case .largeFiles: LargeFilesView().environment(store.largeFiles)
            case .duplicates: DuplicatesView().environment(store.duplicates)
            case .apps: AppsView().environment(store.apps)
            case .startup: StartupView().environment(store.startup)
            case .health: MonitorView()
            case .activity: ActivityView().environment(store.activity)
            case .hardware: HardwareView().environment(store.hardware)
            case .history: HistoryView()
            }
        }
    }
}
