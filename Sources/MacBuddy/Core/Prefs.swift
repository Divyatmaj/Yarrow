import Foundation

/// Small UserDefaults-backed settings, readable from any thread.
enum Prefs {
    private static var d: UserDefaults { .standard }

    static var gentleScanning: Bool {
        get { d.object(forKey: "gentleScanning") as? Bool ?? true }
        set { d.set(newValue, forKey: "gentleScanning") }
    }
    static var notificationsEnabled: Bool {
        get { d.object(forKey: "notificationsEnabled") as? Bool ?? true }
        set { d.set(newValue, forKey: "notificationsEnabled") }
    }
    /// Seconds between monitor samples.
    static var sampleInterval: Double {
        get { d.object(forKey: "sampleInterval") as? Double ?? 5 }
        set { d.set(newValue, forKey: "sampleInterval") }
    }
    static var largeFileThresholdMB: Int {
        get { d.object(forKey: "largeFileThresholdMB") as? Int ?? 200 }
        set { d.set(newValue, forKey: "largeFileThresholdMB") }
    }
    static var staleDays: Int {
        get { d.object(forKey: "staleDays") as? Int ?? 90 }
        set { d.set(newValue, forKey: "staleDays") }
    }

    static var menuBarShowsCPU: Bool {
        get { d.object(forKey: "menuBarShowsCPU") as? Bool ?? true }
        set { d.set(newValue, forKey: "menuBarShowsCPU") }
    }
    static var didOfferLoginItem: Bool {
        get { d.bool(forKey: "didOfferLoginItem") }
        set { d.set(newValue, forKey: "didOfferLoginItem") }
    }

    static var checksForUpdates: Bool {
        get { d.object(forKey: "checksForUpdates") as? Bool ?? true }
        set { d.set(newValue, forKey: "checksForUpdates") }
    }
    /// The last version we sent a notification about, so each one is announced once.
    static var lastUpdateNotice: String? {
        get { d.string(forKey: "lastUpdateNotice") }
        set { d.set(newValue, forKey: "lastUpdateNotice") }
    }
    static var reopenAtLoginAfterUpdate: Bool {
        get { d.bool(forKey: "reopenAtLoginAfterUpdate") }
        set { d.set(newValue, forKey: "reopenAtLoginAfterUpdate") }
    }

    /// Still named after the app's first name, so existing history and incidents are kept.
    static var supportDirectory: URL {
        let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Mac Buddy", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}
