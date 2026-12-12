import Foundation

/// Plain-English explanations for the processes that most often make a Mac hot or slow.
enum ProcessCatalog {
    struct Info {
        let friendly: String
        let what: String
        let advice: String
        let category: Category
    }

    enum Category: String {
        case iCloud, spotlight, xcode, browser, docker, script, system, photos, backup, update, security, media, other
    }

    static func lookup(_ processName: String) -> Info? {
        if let exact = table[processName] { return exact }
        for (prefix, info) in prefixes where processName.hasPrefix(prefix) { return info }
        return nil
    }

    /// Explanation for an app group (as produced by the sampler), falling back to its main process name.
    static func explain(group: String, names: [String]) -> Info {
        if let g = groups[group] { return g }
        for n in names { if let i = lookup(n) { return i } }
        if group.contains("(from ") {
            return Info(friendly: group, what: "A command-line program you started from a terminal or editor.",
                        advice: "Check the terminal window that started it — it may still be running a long job.", category: .script)
        }
        return Info(friendly: group, what: "An app running on your Mac.",
                    advice: "If you aren't using \(group) right now, quitting it will cool things down.", category: .other)
    }

    private static let iCloud = Info(
        friendly: "iCloud Drive sync",
        what: "Uploads and downloads files in iCloud Drive (including Desktop & Documents if they sync).",
        advice: "Heavy when many files change at once — e.g. a code project, node_modules or build output inside Desktop/Documents. Keep projects in a folder outside iCloud, or pause sync while working.",
        category: .iCloud)
    private static let spotlight = Info(
        friendly: "Spotlight indexing",
        what: "Builds the search index after files change, after updates, or when a disk is connected.",
        advice: "Usually settles within minutes. If it keeps running, add busy folders (projects, node_modules, VMs) to System Settings › Spotlight › Search Privacy.",
        category: .spotlight)
    private static let xcodeBuild = Info(
        friendly: "Xcode build & indexing",
        what: "Compiles your project and indexes its source so autocomplete works.",
        advice: "Normal while building. If it never stops, delete DerivedData (Smart Cleanup) and make sure the project isn't in an iCloud-synced folder.",
        category: .xcode)
    private static let windowServer = Info(
        friendly: "WindowServer (screen drawing)",
        what: "Draws everything on screen. High usage means apps are redrawing a lot — many windows, animations, external displays.",
        advice: "When it's high and the Mac stops responding to input, something else is starving it; look at the other entries. Closing windows and heavy browser tabs helps.",
        category: .system)
    private static let kernel = Info(
        friendly: "kernel_task (macOS cooling itself)",
        what: "When the Mac is too hot, macOS deliberately occupies the CPU to slow other apps down.",
        advice: "This is a symptom, not the cause — the real cause is whatever else is busy right before it.",
        category: .system)
    private static let python = Info(
        friendly: "Python",
        what: "A Python program — a script, notebook, local server or research tool.",
        advice: "Long-running number-crunching (backtests, optimisers, data loading) keeps cores busy. Lower its parallelism or run it while plugged in on a hard surface.",
        category: .script)
    private static let node = Info(
        friendly: "Node.js",
        what: "A JavaScript process — dev servers, Metro bundler, build tools, VS Code extensions.",
        advice: "File watchers on huge folders (node_modules) burn CPU. Stop dev servers you aren't using.",
        category: .script)

    private static let storageCalc = Info(
        friendly: "macOS storage calculation",
        what: "System Settings › Storage measuring how much space apps, documents and system data use.",
        advice: "Runs while the Storage page (or 'About This Mac › Storage') is open. Close it once the bars appear.",
        category: .system)

    private static let table: [String: Info] = [
        "bird": iCloud, "cloudd": iCloud, "fileproviderd": iCloud, "FileProvider": iCloud,
        "CloudDocsDaemon": iCloud, "nsurlsessiond": Info(friendly: "Background downloads", what: "Handles background network transfers for apps and iCloud.", advice: "Usually a sync or update downloading. It finishes on its own.", category: .iCloud),
        "mds": spotlight, "mds_stores": spotlight, "mdworker": spotlight, "mdworker_shared": spotlight,
        "corespotlightd": spotlight, "mdsync": spotlight,
        "XCBBuildService": xcodeBuild, "SWBBuildService": xcodeBuild, "SourceKitService": xcodeBuild,
        "sourcekit-lsp": xcodeBuild, "swift-frontend": xcodeBuild, "clang": xcodeBuild, "ld": xcodeBuild,
        "ibtoold": xcodeBuild, "XCPreviewAgent": xcodeBuild, "swift-build": xcodeBuild,
        "WindowServer": windowServer, "kernel_task": kernel,
        "python": python, "python3": python, "Python": python, "uvicorn": python,
        "node": node, "bun": node, "deno": node,
        "photoanalysisd": Info(friendly: "Photos analysis", what: "Scans your photo library for faces, objects and memories.", advice: "Runs mostly when plugged in and idle; it finishes after a big import.", category: .photos),
        "mediaanalysisd": Info(friendly: "Media analysis", what: "Analyses photos and videos for Live Text, search and Visual Look Up.", advice: "Temporary after importing lots of media.", category: .photos),
        "backupd": Info(friendly: "Time Machine", what: "Backing up your files.", advice: "Normal while a backup runs.", category: .backup),
        "softwareupdated": Info(friendly: "Software Update", what: "Downloading or preparing a macOS update.", advice: "Finishes on its own; installing the pending update stops it.", category: .update),
        "XprotectService": Info(friendly: "XProtect malware scan", what: "Apple's built-in malware scanner checking files.", advice: "Short bursts are normal.", category: .security),
        "syspolicyd": Info(friendly: "Gatekeeper", what: "Checks newly opened apps and downloads.", advice: "Spikes after installing or opening many new apps or scripts.", category: .security),
        "trustd": Info(friendly: "Certificate checks", what: "Verifies code signatures and certificates.", advice: "Brief spikes are normal.", category: .security),
        "coreaudiod": Info(friendly: "Audio", what: "Handles sound input/output.", advice: "High only with audio apps or a stuck audio device.", category: .media),
        "VTDecoderXPCService": Info(friendly: "Video decoding", what: "Decodes video for apps playing media.", advice: "Normal during video playback.", category: .media),
        "com.docker.backend": Info(friendly: "Docker", what: "Runs the Linux VM that hosts your containers.", advice: "Containers keep running even when you're not using them. Quit Docker Desktop when you don't need it.", category: .docker),
        "com.docker.virtualization": Info(friendly: "Docker", what: "Docker's virtual machine.", advice: "Quit Docker Desktop when you don't need it.", category: .docker),
        "qemu-system-aarch64": Info(friendly: "Virtual machine", what: "An emulated computer (Docker/UTM/Android emulator).", advice: "VMs use a lot of CPU; shut down ones you aren't using.", category: .docker),
        "launchd": Info(friendly: "launchd", what: "macOS's process starter.", advice: "Rarely the real cause.", category: .system),
        "StorageManagementService": storageCalc, "ApplicationsStorageExtension": storageCalc, "Storage": storageCalc,
        "Spotlight": spotlight,
        "MenuBarAgent": Info(friendly: "macOS menu bar", what: "Draws the menu bar and its status icons.", advice: "Briefly busy when menu bar items update; if it stays high, an app's menu bar icon is redrawing constantly.", category: .system),
        "ControlCenter": Info(friendly: "Control Center", what: "macOS's menu bar controls (Wi-Fi, sound, battery…).", advice: "Rarely a real cause.", category: .system),
        "Finder": Info(friendly: "Finder", what: "Shows files and folders.", advice: "High when previewing or calculating sizes of huge folders.", category: .system),
    ]

    private static let prefixes: [(String, Info)] = [
        ("com.apple.CloudDocs", iCloud),
        ("com.apple.FileProvider", iCloud),
        ("mdworker", spotlight),
        ("python3.", python),
        ("Google Chrome Helper", Info(friendly: "Google Chrome", what: "Chrome tabs and extensions.", advice: "Each tab is its own process. Close heavy tabs (video, web apps) or use Chrome's Memory Saver.", category: .browser)),
        ("Safari", Info(friendly: "Safari", what: "Safari web pages.", advice: "Close heavy tabs.", category: .browser)),
        ("com.apple.WebKit", Info(friendly: "Web content", what: "A web page rendered inside Safari or another app.", advice: "Close heavy tabs or web views.", category: .browser)),
    ]

    private static let groups: [String: Info] = [
        "Xcode": xcodeBuild,
        "Simulator": Info(friendly: "iOS Simulator", what: "Runs a simulated iPhone/iPad — a full copy of iOS.", advice: "Shut down simulators when not testing (Device › Shut Down).", category: .xcode),
        "Google Chrome": Info(friendly: "Google Chrome", what: "All Chrome windows, tabs and extensions combined.", advice: "Close heavy tabs (video, Figma, web IDEs) and unused extensions.", category: .browser),
        "Docker": Info(friendly: "Docker Desktop", what: "Runs your containers in a Linux VM.", advice: "Quit Docker when you don't need it.", category: .docker),
        "AlphaHarness": Info(friendly: "AlphaHarness", what: "Your WorldQuant BRAIN research tool: runs a local Python server, an Optuna optimiser and a DuckDB data catalog while keeping simulation slots busy.", advice: "Run fewer search tasks at once, and keep the app window closed during long runs (its web view redraws constantly). Simulations themselves run on BRAIN's servers.", category: .script),
    ]
}
