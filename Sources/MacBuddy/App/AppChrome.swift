import AppKit
import Carbon.HIToolbox
import ServiceManagement

/// Global keyboard shortcut (⌃⌥M) that brings Mac Buddy forward from anywhere.
/// Uses Carbon hot keys, which need no Accessibility permission.
enum HotKey {
    nonisolated(unsafe) static var handler: (() -> Void)?
    nonisolated(unsafe) private static var ref: EventHotKeyRef?
    static let display = "⌃⌥M"

    static func register() {
        guard ref == nil else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            DispatchQueue.main.async { HotKey.handler?() }
            return noErr
        }, 1, &spec, nil, nil)
        let id = EventHotKeyID(signature: OSType(0x4D42_4459), id: 1) // "MBDY"
        RegisterEventHotKey(UInt32(kVK_ANSI_M), UInt32(controlKey | optionKey), id, GetApplicationEventTarget(), 0, &ref)
    }
}

/// Start-at-login through the modern Login Items API.
enum LoginItem {
    static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }

    @discardableResult
    static func set(_ on: Bool) -> String? {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    /// True when macOS started us as part of logging in (so we stay in the menu bar only).
    static var launchedAtLogin: Bool {
        if let ev = NSAppleEventManager.shared().currentAppleEvent,
           ev.eventID == kAEOpenApplication,
           ev.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem {
            return true
        }
        return ProcessInfo.processInfo.systemUptime < 180   // fallback: started right after boot/login
    }
}

/// SwiftUI names the window after the scene id (sometimes with a suffix).
func isMainWindow(_ w: NSWindow) -> Bool {
    if let id = w.identifier?.rawValue, id == "main" || id.hasPrefix("main-") { return true }
    return w.title == "Mac Buddy" && !(w is NSPanel)
}
