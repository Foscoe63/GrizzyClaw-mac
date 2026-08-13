import Foundation

/// Lists Hugging Face model repo ids found on disk under an MLX ``GrizzyClawPaths``/Hub download root (no MLX frameworks — safe for GrizzyClawAgent).
///
/// Matches legacy Swift Hub layout (`models/<namespace>/<repo>/`) and Python-compatible `hub/models--*` cache folders (swift-huggingface).
public enum CachedMLXHubRepoIds {
    /// `namespace/name` with exactly one `/` (Hugging Face repo id shape).
    public static func isValidRepoIdString(_ s: String) -> Bool {
        let parts = s.split(separator: "/", maxSplits: 1, omittingEmptySubsequences: true)
        guard parts.count == 2 else { return false }
        return !parts[0].isEmpty && !parts[1].isEmpty
    }

    /// True when ``directory`` looks like a materialised Hub snapshot with a loadable MLX ``config.json``.
    public static func looksLikeInstalledModel(directory: URL) -> Bool {
        validateModelFolder(directory: directory).isLoadable
    }

    /// Validates ``config.json`` for MLX chat loading (not just file existence).
    public static func validateModelFolder(directory: URL) -> MLXModelFolderValidation {
        let configURL = directory.appendingPathComponent("config.json", isDirectory: false)
        guard FileManager.default.fileExists(atPath: configURL.path) else {
            return .missingConfig
        }
        let data: Data
        do {
            data = try Data(contentsOf: configURL)
        } catch {
            return .unreadableConfig
        }
        if isGitLFSPointer(data) {
            return .gitLFSPointer
        }
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return .invalidJSON
        }
        guard let modelType = object["model_type"] as? String, !modelType.isEmpty else {
            return .missingModelType
        }
        return .ok(modelType: modelType)
    }

    /// Detects unfetched Git LFS stub files (common in partial Hugging Face checkouts).
    public static func isGitLFSPointer(_ data: Data) -> Bool {
        guard let prefix = String(data: data.prefix(128), encoding: .utf8) else { return false }
        return prefix.hasPrefix("version https://git-lfs.github.com/spec/v1")
    }

    /// Infers a Hugging Face repo id from a path under ``hub/models--org--repo/…``.
    public static func inferHubRepoId(from modelDirectory: URL) -> String? {
        var url = modelDirectory.standardizedFileURL
        for _ in 0..<8 {
            let name = url.lastPathComponent
            if name.hasPrefix("models--"), let id = repoIdFromHubCacheFolderName(name) {
                return id
            }
            let parent = url.deletingLastPathComponent()
            if parent.path == url.path { break }
            url = parent
        }
        return nil
    }

    /// Hub repo id to use when local files fail — prefers ``repoId`` unless it is a ``local/`` alias.
    public static func hubRepoIdForDownload(repoId: String, localDirectory: URL) -> String? {
        let trimmed = repoId.trimmingCharacters(in: .whitespacesAndNewlines)
        if isLocalRepoId(trimmed) {
            return inferHubRepoId(from: localDirectory)
        }
        guard isValidRepoIdString(trimmed) else { return nil }
        return trimmed
    }

    /// Local snapshot directory for ``repoId`` under a Hub ``downloadRoot``, if present and loadable.
    /// Prefers Swift Hub layout `models/<namespace>/<repo>/`, then Python `hub/models--…/snapshots/<rev>/`.
    public static func localModelDirectory(
        downloadRoot: URL,
        repoId: String,
        revision: String = "main"
    ) -> URL? {
        let trimmed = repoId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isValidRepoIdString(trimmed) else { return nil }
        let parts = trimmed.split(separator: "/", maxSplits: 1, omittingEmptySubsequences: true)
        let ns = String(parts[0])
        let name = String(parts[1])

        if ns == "local" {
            let direct = downloadRoot.appendingPathComponent(name, isDirectory: true)
            if looksLikeInstalledModel(directory: direct) {
                return direct
            }
            if downloadRoot.lastPathComponent == name, looksLikeInstalledModel(directory: downloadRoot) {
                return downloadRoot
            }
            return nil
        }

        let flatDir = downloadRoot
            .appendingPathComponent(ns, isDirectory: true)
            .appendingPathComponent(name, isDirectory: true)
        if looksLikeInstalledModel(directory: flatDir) {
            return flatDir
        }

        let swiftDir = downloadRoot
            .appendingPathComponent("models", isDirectory: true)
            .appendingPathComponent(ns, isDirectory: true)
            .appendingPathComponent(name, isDirectory: true)
        if looksLikeInstalledModel(directory: swiftDir) {
            return swiftDir
        }

        let folder = "models--" + ns.replacingOccurrences(of: "/", with: "--") + "--" + name.replacingOccurrences(of: "/", with: "--")
        let snaps = downloadRoot
            .appendingPathComponent("hub", isDirectory: true)
            .appendingPathComponent(folder, isDirectory: true)
            .appendingPathComponent("snapshots", isDirectory: true)
        let preferred = snaps.appendingPathComponent(revision, isDirectory: true)
        if looksLikeInstalledModel(directory: preferred) {
            return preferred
        }
        if let children = try? FileManager.default.contentsOfDirectory(
            at: snaps,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) {
            for child in children where looksLikeInstalledModel(directory: child) {
                return child
            }
        }
        return nil
    }

    /// Decodes `models--namespace--repo-name` folder names (Python hub cache).
    private static func repoIdFromHubCacheFolderName(_ folderName: String) -> String? {
        guard folderName.hasPrefix("models--") else { return nil }
        let body = String(folderName.dropFirst("models--".count))
        var start = body.startIndex
        while start < body.endIndex {
            guard let range = body[start...].range(of: "--") else { break }
            let left = String(body[..<range.lowerBound])
            let right = String(body[range.upperBound...])
            let candidate = "\(left)/\(right)"
            if isValidRepoIdString(candidate) {
                return candidate
            }
            start = body.index(after: range.lowerBound)
        }
        return nil
    }

    private static func listRepoIdsFromPythonHubLayout(downloadRoot: URL) -> [String] {
        let hub = downloadRoot.appendingPathComponent("hub", isDirectory: true)
        guard let contents = try? FileManager.default.contentsOfDirectory(
            at: hub,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }
        var ids: Set<String> = []
        for u in contents {
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: u.path, isDirectory: &isDir), isDir.boolValue else {
                continue
            }
            let name = u.lastPathComponent
            guard let id = repoIdFromHubCacheFolderName(name) else { continue }
            if localModelDirectory(downloadRoot: downloadRoot, repoId: id) != nil {
                ids.insert(id)
            }
        }
        return Array(ids)
    }

    private static func listRepoIdsFromSwiftHubLayout(downloadRoot: URL) -> [String] {
        let modelsRoot = downloadRoot.appendingPathComponent("models", isDirectory: true)
        guard let orgURLs = try? FileManager.default.contentsOfDirectory(
            at: modelsRoot,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }
        var ids: Set<String> = []
        for orgURL in orgURLs {
            var orgIsDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: orgURL.path, isDirectory: &orgIsDir), orgIsDir.boolValue else {
                continue
            }
            let org = orgURL.lastPathComponent
            if org.hasPrefix(".") { continue }
            guard let repoURLs = try? FileManager.default.contentsOfDirectory(
                at: orgURL,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            ) else {
                continue
            }
            for repoURL in repoURLs {
                var repoIsDir: ObjCBool = false
                guard FileManager.default.fileExists(atPath: repoURL.path, isDirectory: &repoIsDir), repoIsDir.boolValue else {
                    continue
                }
                let repoName = repoURL.lastPathComponent
                if repoName.hasPrefix(".") { continue }
                let candidate = "\(org)/\(repoName)"
                guard isValidRepoIdString(candidate), looksLikeInstalledModel(directory: repoURL) else { continue }
                ids.insert(candidate)
            }
        }
        return Array(ids)
    }

    /// Sorted unique repo ids under ``downloadRoot`` (Swift `models/…`, Python `hub/…`, flat `org/repo`, and `local/<name>` single-folder roots).
    /// Only folders that contain `config.json` (via snapshot resolution for Python layout) are returned.
    public static func listRepoIds(downloadRoot: URL) -> [String] {
        var combined = Set<String>()
        combined.formUnion(listRepoIdsFromSwiftHubLayout(downloadRoot: downloadRoot))
        combined.formUnion(listRepoIdsFromPythonHubLayout(downloadRoot: downloadRoot))
        combined.formUnion(listRepoIdsFromFlatOrgRepoLayout(downloadRoot: downloadRoot))
        combined.formUnion(listRepoIdsFromLocalSingleFolderRoots(downloadRoot: downloadRoot))
        return combined.sorted()
    }

    /// `downloadRoot/<org>/<repo>/config.json` without a `models/` prefix (common when users point at a folder of checkpoints).
    private static func listRepoIdsFromFlatOrgRepoLayout(downloadRoot: URL) -> [String] {
        guard let orgURLs = try? FileManager.default.contentsOfDirectory(
            at: downloadRoot,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }
        var ids: Set<String> = []
        for orgURL in orgURLs {
            var orgIsDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: orgURL.path, isDirectory: &orgIsDir), orgIsDir.boolValue else {
                continue
            }
            let org = orgURL.lastPathComponent
            if org.hasPrefix(".") || org == "models" || org == "hub" { continue }
            guard let repoURLs = try? FileManager.default.contentsOfDirectory(
                at: orgURL,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            ) else {
                continue
            }
            for repoURL in repoURLs {
                var repoIsDir: ObjCBool = false
                guard FileManager.default.fileExists(atPath: repoURL.path, isDirectory: &repoIsDir), repoIsDir.boolValue else {
                    continue
                }
                let repoName = repoURL.lastPathComponent
                if repoName.hasPrefix(".") { continue }
                let candidate = "\(org)/\(repoName)"
                guard isValidRepoIdString(candidate), looksLikeInstalledModel(directory: repoURL) else { continue }
                ids.insert(candidate)
            }
        }
        return Array(ids)
    }

    /// When ``downloadRoot`` itself (or an immediate child) is a materialised model folder, expose `local/<folderName>`.
    private static func listRepoIdsFromLocalSingleFolderRoots(downloadRoot: URL) -> [String] {
        var ids: Set<String> = []
        if looksLikeInstalledModel(directory: downloadRoot) {
            ids.insert(localRepoId(folderName: downloadRoot.lastPathComponent))
        }
        guard let children = try? FileManager.default.contentsOfDirectory(
            at: downloadRoot,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return Array(ids)
        }
        for child in children {
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: child.path, isDirectory: &isDir), isDir.boolValue else {
                continue
            }
            let name = child.lastPathComponent
            if name.hasPrefix(".") || name == "models" || name == "hub" { continue }
            // Skip org folders handled by flat org/repo scan (they contain subdirs, not config.json at org level).
            if looksLikeInstalledModel(directory: child) {
                ids.insert(localRepoId(folderName: name))
            }
        }
        return Array(ids)
    }

    public static func localRepoId(folderName: String) -> String {
        "local/\(folderName)"
    }

    public static func isLocalRepoId(_ repoId: String) -> Bool {
        repoId.hasPrefix("local/")
    }

    public static func localFolderName(from repoId: String) -> String? {
        guard isLocalRepoId(repoId) else { return nil }
        let name = String(repoId.dropFirst("local/".count))
        return name.isEmpty ? nil : name
    }
}
