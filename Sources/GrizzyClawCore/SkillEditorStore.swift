import Foundation

public struct SkillDocument: Identifiable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var description: String
    public var version: String
    public var markdown: String

    public init(
        id: String,
        name: String = "",
        description: String = "",
        version: String = "1.0.0",
        markdown: String = ""
    ) {
        self.id = id
        self.name = name
        self.description = description
        self.version = version
        self.markdown = markdown
    }

    public var displayName: String {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return n.isEmpty ? id : n
    }
}

public enum SkillEditorStore {
    public static func list(at root: URL = GrizzyClawPaths.skillsDirectory) throws -> [SkillDocument] {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let children = (try? FileManager.default.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        )) ?? []
        var docs: [SkillDocument] = []
        for url in children {
            let isDir = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            if isDir {
                let skill = url.appendingPathComponent("SKILL.md")
                if FileManager.default.fileExists(atPath: skill.path) {
                    docs.append(try load(id: url.lastPathComponent, root: root))
                }
                continue
            }
            if url.pathExtension.lowercased() == "md" {
                docs.append(try loadFile(url, id: url.deletingPathExtension().lastPathComponent))
            }
        }
        return docs.sorted { $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending }
    }

    public static func load(id: String, root: URL = GrizzyClawPaths.skillsDirectory) throws -> SkillDocument {
        let folder = root.appendingPathComponent(id, isDirectory: true)
        let skillMD = folder.appendingPathComponent("SKILL.md")
        if FileManager.default.fileExists(atPath: skillMD.path) {
            return try loadFile(skillMD, id: id)
        }
        let loose = root.appendingPathComponent("\(id).md")
        if FileManager.default.fileExists(atPath: loose.path) {
            return try loadFile(loose, id: id)
        }
        return SkillDocument(id: id, markdown: defaultTemplate(id: id))
    }

    public static func save(_ doc: SkillDocument, root: URL = GrizzyClawPaths.skillsDirectory) throws {
        let safeId = PluginSandbox.sanitizePluginId(doc.id)
        guard !safeId.isEmpty else { return }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let folder = root.appendingPathComponent(safeId, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let body = renderedMarkdown(doc)
        try body.write(to: folder.appendingPathComponent("SKILL.md"), atomically: true, encoding: .utf8)
    }

    public static func delete(id: String, root: URL = GrizzyClawPaths.skillsDirectory) throws {
        let folder = root.appendingPathComponent(id, isDirectory: true)
        if FileManager.default.fileExists(atPath: folder.path) {
            try FileManager.default.removeItem(at: folder)
        }
        let loose = root.appendingPathComponent("\(id).md")
        if FileManager.default.fileExists(atPath: loose.path) {
            try FileManager.default.removeItem(at: loose)
        }
    }

    public static func bumpVersion(_ version: String) -> String {
        let parts = version.split(separator: ".").compactMap { Int($0) }
        if parts.count >= 3 {
            return "\(parts[0]).\(parts[1]).\(parts[2] + 1)"
        }
        if parts.count == 2 {
            return "\(parts[0]).\(parts[1]).1"
        }
        if parts.count == 1 {
            return "\(parts[0]).0.1"
        }
        return "1.0.1"
    }

    public static func defaultTemplate(id: String) -> String {
        """
        ---
        name: \(id)
        description: Describe what this skill does.
        version: 1.0.0
        ---

        # \(id)

        Write instructions the agent should follow when this skill is enabled.
        """
    }

    private static func loadFile(_ url: URL, id: String) throws -> SkillDocument {
        let text = try String(contentsOf: url, encoding: .utf8)
        let parsed = parseFrontMatter(text)
        return SkillDocument(
            id: id,
            name: parsed["name"] ?? id,
            description: parsed["description"] ?? "",
            version: parsed["version"] ?? "1.0.0",
            markdown: text
        )
    }

    public static func parseFrontMatter(_ markdown: String) -> [String: String] {
        let trimmed = markdown.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("---") else { return [:] }
        let rest = trimmed.dropFirst(3)
        guard let end = rest.range(of: "\n---") else { return [:] }
        let block = rest[rest.startIndex ..< end.lowerBound]
        var out: [String: String] = [:]
        for line in block.split(separator: "\n") {
            let raw = String(line).trimmingCharacters(in: .whitespaces)
            guard !raw.isEmpty, let colon = raw.firstIndex(of: ":") else { continue }
            let key = String(raw[..<colon]).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            var value = String(raw[raw.index(after: colon)...]).trimmingCharacters(in: .whitespacesAndNewlines)
            if value.hasPrefix("\""), value.hasSuffix("\""), value.count >= 2 {
                value = String(value.dropFirst().dropLast())
            }
            if !key.isEmpty { out[key] = value }
        }
        return out
    }

    private static func renderedMarkdown(_ doc: SkillDocument) -> String {
        let existing = parseFrontMatter(doc.markdown)
        if !existing.isEmpty {
            return doc.markdown
        }
        return """
        ---
        name: \(doc.displayName)
        description: \(doc.description)
        version: \(doc.version)
        ---

        \(doc.markdown)
        """
    }
}
