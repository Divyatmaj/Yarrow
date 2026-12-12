import SwiftUI

@main
struct MacBuddyApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        Window("Mac Buddy", id: "main") {
            RootView()
                .environment(delegate.store.monitor)
                .environment(delegate.store.cleanup)
                .environment(delegate.store)
                .frame(minWidth: 980, minHeight: 640)
        }
        .defaultSize(width: 1180, height: 760)

        MenuBarExtra {
            MenuBarPanel()
                .environment(delegate.store.monitor)
                .environment(delegate.store)
        } label: {
            MenuBarLabel().environment(delegate.store.monitor)
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView().environment(delegate.store.monitor)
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
    var section: SidebarSection = .overview
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    @MainActor let store = AppStore()

    func applicationWillFinishLaunching(_ notification: Notification) { SelfTest.runIfRequested() }

    @MainActor func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
        store.monitor.start()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

enum SidebarSection: String, CaseIterable, Identifiable {
    case overview, cleanup, explorer, largeFiles, duplicates, apps, startup, health, history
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
                Section("Storage") {
                    ForEach([SidebarSection.overview, .cleanup, .explorer, .largeFiles, .duplicates, .apps]) { s in
                        Label(s.title, systemImage: s.icon).tag(s)
                    }
                }
                Section("Performance") {
                    ForEach([SidebarSection.health, .startup, .history]) { s in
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
            case .history: HistoryView()
            }
        }
    }
}
