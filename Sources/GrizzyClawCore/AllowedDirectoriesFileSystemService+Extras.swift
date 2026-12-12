import Foundation

extension AllowedDirectoriesFileSystemService {
    public static func fileInfo(path: String, config: UserConfigSnapshot? = nil) -> [String: Any] {
        let allowed = AllowedDirectoriesPolicy.effectiveDirectories(from: config)
        do {
            let url = try AllowedDirectoriesPolicy.validateAccess(to: path, allowedDirectories: allowed)
            let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
            let iso = ISO8601DateFormatter()
            return [
                "ok": true, "path": url.path,
                "is_directory": (attrs[.type] as? FileAttributeType) == .typeDirectory,
                "size": (attrs[.size] as? NSNumber)?.intValue ?? 0,
                "modified": (attrs[.modificationDate] as? Date).map(iso.string) ?? "",
            ]
        } catch { return ["ok": false, "error": error.localizedDescription, "path": path] }
    }

    public static func moveFile(from: String, to: String, overwrite: Bool = false, config: UserConfigSnapshot? = nil) -> [String: Any] {
        let allowed = AllowedDirectoriesPolicy.effectiveDirectories(from: config)
        do {
            let src = try AllowedDirectoriesPolicy.validateAccess(to: from, allowedDirectories: allowed)
            let dst = try AllowedDirectoriesPolicy.validateAccess(to: to, allowedDirectories: allowed)
            let fm = FileManager.default
            guard fm.fileExists(atPath: src.path) else { return ["ok": false, "error": "Source not found at '\(src.path)'"] }
            if fm.fileExists(atPath: dst.path) {
                guard overwrite else { return ["ok": false, "error": "Destination exists; pass overwrite=true to replace it."] }
                try fm.removeItem(at: dst)
            }
            try fm.createDirectory(at: dst.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fm.moveItem(at: src, to: dst)
            return ["ok": true, "from": src.path, "to": dst.path]
        } catch { return ["ok": false, "error": error.localizedDescription] }
    }

    /// Case-insensitive filename match (`name`) and/or text match inside UTF-8 files (`contains`).
    public static func searchFiles(
        root: String?, name: String?, contains: String?, limit: Int = 50, config: UserConfigSnapshot? = nil
    ) -> [String: Any] {
        let allowed = AllowedDirectoriesPolicy.effectiveDirectories(from: config)
        let target = (root?.isEmpty == false) ? root! : (allowed.first ?? NSHomeDirectory())
        do {
            let base = try AllowedDirectoriesPolicy.validateAccess(to: target, allowedDirectories: allowed)
            guard name?.isEmpty == false || contains?.isEmpty == false else {
                return ["ok": false, "error": "Provide `name` and/or `contains`."]
            }
            let cap = min(max(1, limit), 200)
            var hits: [[String: Any]] = []
            let en = FileManager.default.enumerator(
                at: base, includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
                options: [.skipsHiddenFiles, .skipsPackageDescendants])
            while let url = en?.nextObject() as? URL, hits.count < cap {
                let v = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
                if let name, !name.isEmpty, !url.lastPathComponent.localizedCaseInsensitiveContains(name) { continue }
                if let contains, !contains.isEmpty {
                    guard v?.isRegularFile == true, (v?.fileSize ?? 0) < 2_000_000,
                          let text = try? String(contentsOf: url, encoding: .utf8),
                          let r = text.range(of: contains, options: .caseInsensitive) else { continue }
                    let line = text[..<r.lowerBound].filter { $0 == "\n" }.count + 1
                    hits.append(["path": url.path, "line": line])
                } else {
                    hits.append(["path": url.path])
                }
            }
            return ["ok": true, "root": base.path, "matches": hits, "count": hits.count, "capped": hits.count >= cap]
        } catch { return ["ok": false, "error": error.localizedDescription] }
    }
}
