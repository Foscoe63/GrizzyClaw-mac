import AppKit
import Foundation

/// Dock icon + Cmd-Tab presence. Menu-bar-first apps start as `.accessory` and become `.regular` while windows are open.
@MainActor
public enum AppActivationPolicy {
    public static let hideDockDefaultsKey = "grizzy.hideDockWhenInactive"

    private static var openWindowCount = 0

    public static var hideDockWhenInactive: Bool {
        get {
            if UserDefaults.standard.object(forKey: hideDockDefaultsKey) == nil { return true }
            return UserDefaults.standard.bool(forKey: hideDockDefaultsKey)
        }
        set {
            UserDefaults.standard.set(newValue, forKey: hideDockDefaultsKey)
            apply()
        }
    }

    public static func applyLaunchPolicy() {
        if hideDockWhenInactive {
            NSApp.setActivationPolicy(.accessory)
        } else {
            NSApp.setActivationPolicy(.regular)
        }
    }

    public static func enter() {
        openWindowCount += 1
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    public static func leave() {
        openWindowCount = max(0, openWindowCount - 1)
        apply()
    }

    public static func syncVisibleWindows() {
        let visible = NSApp.windows.filter { window in
            window.isVisible
                && window.canBecomeMain
                && window.level == .normal
                && !window.title.isEmpty
        }.count
        openWindowCount = visible
        apply()
    }

    private static func apply() {
        if hideDockWhenInactive && openWindowCount == 0 {
            NSApp.setActivationPolicy(.accessory)
        } else {
            NSApp.setActivationPolicy(.regular)
        }
    }
}
