import Foundation

/// Simple glob matching for folder watcher paths (`**`, `*`, `?`).
public enum FolderWatcherGlobMatching {
    public static func matches(relativePath: String, includeGlobs: [String], excludeGlobs: [String]) -> Bool {
        let normalized = relativePath.replacingOccurrences(of: "\\", with: "/")
        for pattern in excludeGlobs where globMatch(pattern: pattern, path: normalized) {
            return false
        }
        if includeGlobs.isEmpty {
            return true
        }
        for pattern in includeGlobs where globMatch(pattern: pattern, path: normalized) {
            return true
        }
        return false
    }

    public static func debounceSeconds(for responsiveness: String) -> TimeInterval {
        switch responsiveness.lowercased() {
        case "fast": return 0.5
        case "patient": return 5.0
        default: return 2.0
        }
    }

    /// Returns true when at least one changed path matches the watcher's include/exclude globs.
    public static func anyChangedPathMatches(
        changedPaths: [String],
        watchRoot: String,
        includeGlobs: [String],
        excludeGlobs: [String]
    ) -> Bool {
        let root = (watchRoot as NSString).standardizingPath
        for path in changedPaths {
            let rel = relativePath(fullPath: path, watchRoot: root)
            if matches(relativePath: rel, includeGlobs: includeGlobs, excludeGlobs: excludeGlobs) {
                return true
            }
        }
        return false
    }

    public static func relativePath(fullPath: String, watchRoot: String) -> String {
        let full = (fullPath as NSString).standardizingPath
        let prefix = watchRoot.hasSuffix("/") ? watchRoot : watchRoot + "/"
        if full.hasPrefix(prefix) {
            return String(full.dropFirst(prefix.count))
        }
        if full == watchRoot {
            return ""
        }
        return (fullPath as NSString).lastPathComponent
    }

    private static func globMatch(pattern: String, path: String) -> Bool {
        let p = pattern.replacingOccurrences(of: "\\", with: "/")
        if p.hasSuffix("/**") {
            let prefix = String(p.dropLast(3))
            return path == prefix || path.hasPrefix(prefix + "/")
        }
        let regex = globToRegex(p)
        return path.range(of: regex, options: .regularExpression) != nil
            || (path as NSString).lastPathComponent.range(of: regex, options: .regularExpression) != nil
    }

    private static func globToRegex(_ glob: String) -> String {
        var out = "^"
        for ch in glob {
            switch ch {
            case "*": out += ".*"
            case "?": out += "."
            case ".": out += "\\."
            default: out.append(ch)
            }
        }
        out += "$"
        return out
    }
}
