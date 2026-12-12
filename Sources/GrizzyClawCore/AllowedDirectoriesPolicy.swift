import Foundation

/// Enforces sandbox boundaries for agent file operations (read, write, edit, list, create, delete).
/// Agents and subagents may only access paths residing inside the configured Allowed Directories.
public enum AllowedDirectoriesPolicy {
    /// Normalizes and standardizes a file or directory path (expanding tildes and resolving standard path components).
    public static func standardizePath(_ rawPath: String) -> String {
        let trimmed = rawPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        let expanded = (trimmed as NSString).expandingTildeInPath
        let url = URL(fileURLWithPath: expanded).standardized
        return url.path
    }

    /// Resolves the effective allowed directories from the snapshot, falling back to disk or defaults.
    public static func effectiveDirectories(from snapshot: UserConfigSnapshot? = nil) -> [String] {
        if let snap = snapshot, !snap.allowedDirectories.isEmpty {
            return snap.allowedDirectories.map { standardizePath($0) }.filter { !$0.isEmpty }
        }
        if let diskSnap = UserConfigSnapshot.loadFromDisk(), !diskSnap.allowedDirectories.isEmpty {
            return diskSnap.allowedDirectories.map { standardizePath($0) }.filter { !$0.isEmpty }
        }
        return UserConfigSnapshot.defaultAllowedDirectories.map { standardizePath($0) }.filter { !$0.isEmpty }
    }

    /// Returns `true` if `targetPath` is within any allowed directory.
    public static func isPathAllowed(_ targetPath: String, allowedDirectories: [String]) -> Bool {
        let stdTarget = standardizePath(targetPath)
        guard !stdTarget.isEmpty else { return false }

        let effective = allowedDirectories.isEmpty
            ? effectiveDirectories()
            : allowedDirectories.map { standardizePath($0) }.filter { !$0.isEmpty }

        for allowed in effective {
            guard !allowed.isEmpty else { continue }
            if stdTarget == allowed {
                return true
            }
            let prefix = allowed.hasSuffix("/") ? allowed : allowed + "/"
            if stdTarget.hasPrefix(prefix) {
                return true
            }
        }
        return false
    }

    /// Validates that `targetPath` is allowed. Returns the standardized file URL or throws `AllowedDirectoryError`.
    @discardableResult
    public static func validateAccess(to targetPath: String, allowedDirectories: [String]) throws -> URL {
        let stdTarget = standardizePath(targetPath)
        guard !stdTarget.isEmpty else {
            throw AllowedDirectoryError.emptyPath
        }
        guard isPathAllowed(stdTarget, allowedDirectories: allowedDirectories) else {
            let effective = allowedDirectories.isEmpty ? effectiveDirectories() : allowedDirectories
            throw AllowedDirectoryError.accessDenied(path: targetPath, allowed: effective)
        }
        return URL(fileURLWithPath: stdTarget)
    }

    public enum AllowedDirectoryError: LocalizedError, Equatable {
        case emptyPath
        case accessDenied(path: String, allowed: [String])
        case fileNotFound(String)
        case notADirectory(String)
        case isDirectoryNotFile(String)

        public var errorDescription: String? {
            switch self {
            case .emptyPath:
                return "Path cannot be empty."
            case .accessDenied(let path, let allowed):
                let list = allowed.map { "  • \($0)" }.joined(separator: "\n")
                return """
                Access denied: Path '\(path)' is outside the configured Allowed Directories.
                Allowed Directories:
                \(list)

                To grant access, add this directory in Preferences → Allowed Directories.
                """
            case .fileNotFound(let path):
                return "File not found at '\(path)'."
            case .notADirectory(let path):
                return "Path '\(path)' is not a directory."
            case .isDirectoryNotFile(let path):
                return "Path '\(path)' is a directory, not a regular file."
            }
        }
    }
}
