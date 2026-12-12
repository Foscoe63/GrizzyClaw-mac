import Foundation
import Yams

/// Minimal read–merge–write edits for `config.yaml` (Python `Settings.to_file` parity for selected keys).
public enum UserConfigYAMLPatch {
    public enum PatchError: Error, LocalizedError {
        case configMissing(URL)
        case loadFailed(String)

        public var errorDescription: String? {
            switch self {
            case .configMissing(let u):
                return "config.yaml not found at \(u.path). Create it with the Python app or add the file manually."
            case .loadFailed(let s):
                return s
            }
        }
    }

    /// Writes `scheduled_task_run_timeout_seconds` (Python `Settings.scheduled_task_run_timeout_seconds`).
    public static func setScheduledTaskRunTimeout(seconds: Int, configURL: URL = GrizzyClawPaths.configYAML) throws {
        try setKeys(["scheduled_task_run_timeout_seconds": seconds], configURL: configURL)
    }

    /// Writes `allowed_directories` to `config.yaml`.
    public static func setAllowedDirectories(_ directories: [String], configURL: URL = GrizzyClawPaths.configYAML) throws {
        try setKeys(["allowed_directories": directories], configURL: configURL)
    }

    /// Merges and writes arbitrary keys to `config.yaml`.
    public static func setKeys(_ entries: [String: Any], configURL: URL = GrizzyClawPaths.configYAML) throws {
        try GrizzyClawPaths.ensureUserDataDirectoryExists()
        let text = (try? String(contentsOf: configURL, encoding: .utf8)) ?? ""
        let parsed: Any? = (try? Yams.load(yaml: text)) ?? nil
        var root = (parsed as? [String: Any]) ?? [:]
        for (k, v) in entries {
            root[k] = v
        }
        let out = try Yams.dump(object: root)
        try out.write(to: configURL, atomically: true, encoding: .utf8)
        NotificationCenter.default.post(name: .grizzyClawConfigYAMLDidChange, object: nil)
    }
}
