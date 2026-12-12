import Foundation

/// Core filesystem execution service for agents and subagents, constrained to Allowed Directories.
public enum AllowedDirectoriesFileSystemService {
    public static func listAllowedDirectories(
        config: UserConfigSnapshot? = nil
    ) -> [String: Any] {
        let dirs = AllowedDirectoriesPolicy.effectiveDirectories(from: config)
        return [
            "ok": true,
            "allowed_directories": dirs,
            "count": dirs.count,
        ]
    }

    public static func readFile(
        path: String,
        offset: Int? = nil,
        limit: Int? = nil,
        config: UserConfigSnapshot? = nil
    ) -> [String: Any] {
        let allowed = AllowedDirectoriesPolicy.effectiveDirectories(from: config)
        do {
            let url = try AllowedDirectoriesPolicy.validateAccess(to: path, allowedDirectories: allowed)
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) else {
                return [
                    "ok": false,
                    "error": "File not found at '\(url.path)'",
                    "path": url.path,
                ]
            }
            guard !isDir.boolValue else {
                return [
                    "ok": false,
                    "error": "Path '\(url.path)' is a directory, not a file. Use list_directory instead.",
                    "path": url.path,
                ]
            }

            let data = try Data(contentsOf: url)
            guard let text = String(data: data, encoding: .utf8) else {
                return [
                    "ok": false,
                    "error": "File at '\(url.path)' could not be decoded as UTF-8 text.",
                    "size_bytes": data.count,
                    "path": url.path,
                ]
            }

            let lines = text.components(separatedBy: "\n")
            let totalLines = lines.count

            var startLine = 1
            if let off = offset, off > 0 {
                startLine = min(off, max(1, totalLines))
            }

            var lineLimit = totalLines
            if let lim = limit, lim > 0 {
                lineLimit = lim
            }

            let sliceStart = max(0, startLine - 1)
            let sliceEnd = min(totalLines, sliceStart + lineLimit)
            let slicedLines = lines[sliceStart..<sliceEnd]
            let content = slicedLines.joined(separator: "\n")

            return [
                "ok": true,
                "path": url.path,
                "content": content,
                "total_lines": totalLines,
                "start_line": startLine,
                "lines_returned": slicedLines.count,
                "size_bytes": data.count,
            ]
        } catch {
            return [
                "ok": false,
                "error": error.localizedDescription,
                "path": path,
            ]
        }
    }

    public static func writeFile(
        path: String,
        content: String,
        config: UserConfigSnapshot? = nil
    ) -> [String: Any] {
        let allowed = AllowedDirectoriesPolicy.effectiveDirectories(from: config)
        do {
            let url = try AllowedDirectoriesPolicy.validateAccess(to: path, allowedDirectories: allowed)
            let parent = url.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
            try content.write(to: url, atomically: true, encoding: .utf8)
            let lines = content.components(separatedBy: "\n").count
            return [
                "ok": true,
                "saved": true,
                "path": url.path,
                "bytes_written": content.utf8.count,
                "lines": lines,
            ]
        } catch {
            return [
                "ok": false,
                "saved": false,
                "error": error.localizedDescription,
                "path": path,
            ]
        }
    }

    public static func editFile(
        path: String,
        oldString: String,
        newString: String,
        replaceAll: Bool = false,
        config: UserConfigSnapshot? = nil
    ) -> [String: Any] {
        let allowed = AllowedDirectoriesPolicy.effectiveDirectories(from: config)
        do {
            let url = try AllowedDirectoriesPolicy.validateAccess(to: path, allowedDirectories: allowed)
            guard FileManager.default.fileExists(atPath: url.path) else {
                return [
                    "ok": false,
                    "error": "File not found at '\(url.path)'",
                    "path": url.path,
                ]
            }
            let current = try String(contentsOf: url, encoding: .utf8)

            guard current.contains(oldString) else {
                return [
                    "ok": false,
                    "error": "The text to replace was not found in '\(url.path)'.",
                    "path": url.path,
                ]
            }

            if !replaceAll {
                let occurrences = current.components(separatedBy: oldString).count - 1
                if occurrences > 1 {
                    return [
                        "ok": false,
                        "error": "The text to replace appears \(occurrences) times in '\(url.path)'. Provide more surrounding context to make it unique, or set replace_all to true.",
                        "path": url.path,
                    ]
                }
            }

            let updated: String
            let replacedCount: Int
            if replaceAll {
                replacedCount = current.components(separatedBy: oldString).count - 1
                updated = current.replacingOccurrences(of: oldString, with: newString)
            } else {
                replacedCount = 1
                if let range = current.range(of: oldString) {
                    updated = current.replacingCharacters(in: range, with: newString)
                } else {
                    updated = current
                }
            }

            try updated.write(to: url, atomically: true, encoding: .utf8)

            return [
                "ok": true,
                "saved": true,
                "path": url.path,
                "replacements_made": replacedCount,
                "size_bytes": updated.utf8.count,
            ]
        } catch {
            return [
                "ok": false,
                "saved": false,
                "error": error.localizedDescription,
                "path": path,
            ]
        }
    }

    public static func listDirectory(
        path: String?,
        recursive: Bool = false,
        limit: Int = 100,
        config: UserConfigSnapshot? = nil
    ) -> [String: Any] {
        let allowed = AllowedDirectoriesPolicy.effectiveDirectories(from: config)
        let target = (path?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
            ? path!
            : (allowed.first ?? ("~/Documents" as NSString).expandingTildeInPath)

        do {
            let url = try AllowedDirectoriesPolicy.validateAccess(to: target, allowedDirectories: allowed)
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue else {
                return [
                    "ok": false,
                    "error": "Directory not found at '\(url.path)'",
                    "path": url.path,
                ]
            }

            var entries: [[String: Any]] = []
            if recursive {
                let enumerator = FileManager.default.enumerator(
                    at: url,
                    includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey],
                    options: [.skipsHiddenFiles]
                )
                while let itemURL = enumerator?.nextObject() as? URL {
                    let rel = itemURL.path.replacingOccurrences(of: url.path.hasSuffix("/") ? url.path : url.path + "/", with: "")
                    let values = try? itemURL.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey])
                    let isDirectory = values?.isDirectory ?? false
                    let size = values?.fileSize ?? 0
                    let modDate = values?.contentModificationDate.map { ISO8601DateFormatter().string(from: $0) } ?? ""

                    entries.append([
                        "name": rel,
                        "path": itemURL.path,
                        "is_directory": isDirectory,
                        "size_bytes": size,
                        "modified_at": modDate,
                    ])
                    if entries.count >= limit { break }
                }
            } else {
                let items = try FileManager.default.contentsOfDirectory(
                    at: url,
                    includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey],
                    options: [.skipsHiddenFiles]
                )
                for itemURL in items.prefix(limit) {
                    let values = try? itemURL.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey])
                    let isDirectory = values?.isDirectory ?? false
                    let size = values?.fileSize ?? 0
                    let modDate = values?.contentModificationDate.map { ISO8601DateFormatter().string(from: $0) } ?? ""

                    entries.append([
                        "name": itemURL.lastPathComponent,
                        "path": itemURL.path,
                        "is_directory": isDirectory,
                        "size_bytes": size,
                        "modified_at": modDate,
                    ])
                }
            }

            return [
                "ok": true,
                "path": url.path,
                "entries": entries,
                "count": entries.count,
            ]
        } catch {
            return [
                "ok": false,
                "error": error.localizedDescription,
                "path": target,
            ]
        }
    }

    public static func createDirectory(
        path: String,
        config: UserConfigSnapshot? = nil
    ) -> [String: Any] {
        let allowed = AllowedDirectoriesPolicy.effectiveDirectories(from: config)
        do {
            let url = try AllowedDirectoriesPolicy.validateAccess(to: path, allowedDirectories: allowed)
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            return [
                "ok": true,
                "created": true,
                "path": url.path,
            ]
        } catch {
            return [
                "ok": false,
                "created": false,
                "error": error.localizedDescription,
                "path": path,
            ]
        }
    }

    public static func deleteFile(
        path: String,
        config: UserConfigSnapshot? = nil
    ) -> [String: Any] {
        let allowed = AllowedDirectoriesPolicy.effectiveDirectories(from: config)
        do {
            let url = try AllowedDirectoriesPolicy.validateAccess(to: path, allowedDirectories: allowed)
            guard FileManager.default.fileExists(atPath: url.path) else {
                return [
                    "ok": false,
                    "deleted": false,
                    "error": "File or directory not found at '\(url.path)'",
                    "path": url.path,
                ]
            }
            try FileManager.default.removeItem(at: url)
            return [
                "ok": true,
                "deleted": true,
                "path": url.path,
            ]
        } catch {
            return [
                "ok": false,
                "deleted": false,
                "error": error.localizedDescription,
                "path": path,
            ]
        }
    }
}
