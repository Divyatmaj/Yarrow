import SwiftUI

@main
struct MacBuddyApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    /// Table selection and focus rings use the Mac's accent colour. This makes it green inside Yarrow only.
    init() { UserDefaults.standard.set(3, forKey: "AppleAccentColor") }

    var body: some Scene {
        Window("Yarrow", id: "main") {
            RootView()
                .environment(delegate.store.monitor)
                .environment(delegate.store.cleanup)
                .environment(delegate.store.updater)
                .environment(delegate.store)
                .frame(minWidth: 980, minHeight: 640)
        }
        .defaultSize(width: 1180, height: 760)
        .commands {
            CommandGroup(after: .appInfo) {
                Button("Check for Updates…") {
                    delegate.store.showMain()
                    Task { await delegate.store.updater.check(); delegate.store.reportCheck() }
                }
            }
        }

        MenuBarExtra {
            MenuBarPanel()
                .tint(.accentFill)
                .buttonStyle(.app)
                .environment(delegate.store.monitor)
                .environment(delegate.store.updater)
                .environment(delegate.store)
        } label: {
            MenuBarLabel()
                .environment(delegate.store.monitor)
                .environment(delegate.store)
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView()
                .tint(.accentFill)
                .environment(delegate.store.monitor)
                .environment(delegate.store.updater)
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
    let updater = Updater()
    var section: SidebarSection = .overview
    var autoDiagnose = false
    var showCPUInMenuBar = Prefs.menuBarShowsCPU
    /// Set by a view that has SwiftUI's openWindow action (the window may not exist yet).
    var openWindowAction: (() -> Void)?

    /// After "Check for Updates…" in the menu: an update shows in the sidebar, anything else needs an answer.
    func reportCheck() {
        let alert = NSAlert()
        switch updater.phase {
        case .upToDate: alert.messageText = "You have the newest version"; alert.informativeText = "Yarrow \(Updater.current)"
        case .failed(let why): alert.messageText = why
        default: return
        }
        alert.runModal()
    }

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
        store.updater.busyReason = { [store] in store.cleanup.isCleaning ? "A cleanup is running. Try again when it's done." : nil }
        listenForUpdateClicks()
        if !DevHooks.rendering { store.updater.start() }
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
        NavigationSplitView {
            Sidebar().navigationSplitViewColumnWidth(min: 200, ideal: 220)
        } detail: {
            Group {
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
            .buttonStyle(.app)
        }
        .tint(.accentFill)
    }
}

/// Drawn by hand because a system sidebar always highlights with the Mac's own accent colour.
struct Sidebar: View {
    @Environment(AppStore.self) private var store
    @FocusState private var focused: Bool

    private static let groups: [(title: String?, items: [SidebarSection])] = [
        (nil, [.overview]),
        ("Storage", [.cleanup, .explorer, .largeFiles, .duplicates, .apps]),
        ("Performance", [.activity, .health, .hardware, .startup]),
        ("Log", [.history]),
    ]
    private static let logo = Bundle.main.image(forResource: "yarrow-logo")

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 10) {
                    if let logo = Self.logo {
                        Image(nsImage: logo).resizable().interpolation(.none).frame(width: 26, height: 26).accessibilityHidden(true)
                    }
                    Text("Yarrow").font(.title3.weight(.semibold))
                }
                .padding(.horizontal, Space.s).padding(.bottom, Space.m)
                ForEach(Self.groups, id: \.items) { group in
                    if let title = group.title {
                        Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                            .padding(.horizontal, Space.s).padding(.top, 14).padding(.bottom, 2)
                            .accessibilityAddTraits(.isHeader)
                    }
                    ForEach(group.items) { row($0) }
                }
            }
            .padding(.horizontal, 10).padding(.vertical, Space.s)
        }
        .focusable().focusEffectDisabled().focused($focused)
        .onMoveCommand { move($0) }
        .safeAreaInset(edge: .bottom) { UpdateCard().buttonStyle(.app).padding(10) }
    }

    private func row(_ s: SidebarSection) -> some View {
        let selected = store.section == s
        return Button { store.section = s; focused = true } label: {
            HStack(spacing: Space.s) {
                Image(systemName: s.icon).foregroundStyle(selected ? Color.accentText : .secondary).frame(width: 20)
                Text(s.title).fontWeight(selected ? .medium : .regular)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Space.s).padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: Radius.control).fill(selected ? Color.accentFill.opacity(0.18) : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func move(_ direction: MoveCommandDirection) {
        let all = Self.groups.flatMap(\.items)
        guard direction == .up || direction == .down, let i = all.firstIndex(of: store.section) else { return }
        store.section = all[min(all.count - 1, max(0, i + (direction == .up ? -1 : 1)))]
    }
}
