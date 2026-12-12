import Foundation

/// Decides whether to show the first-run local-model setup wizard.
public enum LocalSetupWizardGate {
    public static let completedUserDefaultsKey = "grizzy.setupWizardCompleted"

    /// True when the user has not finished/skipped the wizard and there is no existing chat history.
    public static func shouldShow(
        userDefaults: UserDefaults = .standard,
        sessionsDirectory: URL? = nil,
        fileManager: FileManager = .default
    ) -> Bool {
        if userDefaults.bool(forKey: completedUserDefaultsKey) {
            return false
        }
        let dir = sessionsDirectory ?? GrizzyClawPaths.sessionsDirectory
        if hasAnySessionFile(in: dir, fileManager: fileManager) {
            return false
        }
        return true
    }

    public static func markCompleted(userDefaults: UserDefaults = .standard) {
        userDefaults.set(true, forKey: completedUserDefaultsKey)
    }

    public static func hasAnySessionFile(in directory: URL, fileManager: FileManager = .default) -> Bool {
        guard let items = try? fileManager.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else {
            return false
        }
        return items.contains { $0.pathExtension.lowercased() == "json" }
    }
}
