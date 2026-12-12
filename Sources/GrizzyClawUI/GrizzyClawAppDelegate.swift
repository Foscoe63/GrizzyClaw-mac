import AppKit
import GrizzyClawCore

/// AppKit bootstrap for SwiftUI lifecycle: activation policy and single-instance lock must run in
/// `applicationWillFinishLaunching`, not in `App.init()` (too early on some macOS/Xcode combos → no window, immediate exit).
public final class GrizzyClawAppDelegate: NSObject, NSApplicationDelegate {
    private var isShuttingDownForTerminate = false

    public override init() {
        super.init()
        GrizzyClawLaunchDiagnostics.log("GrizzyClawAppDelegate.init")
    }

    public func applicationWillFinishLaunching(_ notification: Notification) {
        GrizzyClawLaunchDiagnostics.log("applicationWillFinishLaunching (before setActivationPolicy)")
        AppActivationPolicy.applyLaunchPolicy()
        GlobalHotkeyMonitor.shared.install()
        NotificationCenter.default.addObserver(
            forName: NSWindow.didBecomeKeyNotification,
            object: nil,
            queue: .main
        ) { _ in
            Task { @MainActor in AppActivationPolicy.syncVisibleWindows() }
        }
        NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification,
            object: nil,
            queue: .main
        ) { _ in
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 80_000_000)
                AppActivationPolicy.syncVisibleWindows()
            }
        }
    }

    public func applicationDidFinishLaunching(_ notification: Notification) {
        GrizzyClawLaunchDiagnostics.log("applicationDidFinishLaunching windows.count=\(NSApp.windows.count)")
        _ = try? GrizzyClawPaths.ensureUserDataDirectoryExists()
        NSApp.activate(ignoringOtherApps: true)
        // Let SwiftUI create the NSWindow first; then take the advisory lock (stderr message won’t precede a blank screen)
        // and force windows forward — some setups leave the process running with no visible window otherwise.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            GrizzyClawLaunchDiagnostics.log("postLaunch: before SingleInstanceLock + orderFront")
            SingleInstanceLock.acquireAdvisoryLock()
            for window in NSApp.windows {
                window.makeKeyAndOrderFront(nil)
            }
            AppActivationPolicy.enter()
            GrizzyClawLaunchDiagnostics.log("postLaunch: after orderFront, windows.count=\(NSApp.windows.count)")
        }
    }

    public func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        AppActivationPolicy.enter()
        NotificationCenter.default.post(name: .grizzyRevealMainWindow, object: nil)
        return true
    }

    public func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if isShuttingDownForTerminate {
            return .terminateNow
        }
        isShuttingDownForTerminate = true
        Task {
            await GrizzyClawFolderWatcherService.shared.stop()
            await GrizzyClawScheduledTaskService.shared.stop()
            ScheduledTaskSchedulerOwnership.release()
            await GrizzyClawNativeDaemonController.shared.stop()
            await MainActor.run {
                NSApp.reply(toApplicationShouldTerminate: true)
            }
        }
        return .terminateLater
    }

    /// Must be `false` here: returning `true` with SwiftUI `WindowGroup`/`Window` has been observed to end the
    /// process during startup before the first window is fully registered (build succeeds, app “stops”, no UI).
    public func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}
