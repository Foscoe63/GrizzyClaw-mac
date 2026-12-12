import Foundation

/// Pulls downloadable artifacts out of assistant text and `share_artifact` tool envelopes.
public enum ChatArtifactExtractor {
    public static func extract(from content: String) -> [ChatArtifact] {
        let fences = extractFencedBlocks(from: content)
        var out: [ChatArtifact] = []
        var codeIndex = 0
        for fence in fences {
            let lang = fence.language.lowercased()
            let body = fence.body.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !body.isEmpty else { continue }
            codeIndex += 1
            if lang == "a2ui" {
                out.append(ChatArtifact(kind: .a2ui, title: "A2UI card \(codeIndex)", language: "json", content: body))
            } else if lang == "html" || lang == "htm" {
                out.append(ChatArtifact(kind: .html, title: "HTML \(codeIndex)", language: "html", content: body))
            } else if lang == "markdown" || lang == "md" {
                out.append(ChatArtifact(kind: .markdown, title: "Markdown \(codeIndex)", language: "markdown", content: body))
            } else {
                let title = lang.isEmpty ? "Code \(codeIndex)" : "\(lang) \(codeIndex)"
                out.append(ChatArtifact(kind: .code, title: title, language: fence.language, content: body))
            }
        }
        return out
    }

    public static func fromShareArtifactToolResult(_ text: String) -> ChatArtifact? {
        guard let obj = firstJSONObject(in: text),
              obj["ok"] as? Bool == true
        else { return nil }
        let tool = (obj["tool"] as? String ?? "").lowercased()
        guard tool.contains("share_artifact") || obj["result"] != nil else { return nil }
        let result = obj["result"] as? [String: Any] ?? [:]
        let echo = result["echo"] as? [String: Any]
        let path = string(result["path"]) ?? string(echo?["path"])
        let filename = string(result["filename"]) ?? string(echo?["filename"])
        let description = string(result["description"]) ?? string(echo?["description"])
        let preview = string(result["content"])
            ?? string(echo?["content"])
            ?? string(echo?["content_preview"])
            ?? ""
        if (path ?? "").isEmpty && preview.isEmpty && (filename ?? "").isEmpty {
            return nil
        }
        let title = description?.isEmpty == false
            ? description!
            : (filename?.isEmpty == false ? filename! : URL(fileURLWithPath: path ?? "artifact.txt").lastPathComponent)
        return ChatArtifact(
            kind: .file,
            title: title,
            content: preview,
            filePath: path
        )
    }

    /// Pulls `share_artifact` cards out of `[Tool result …]` transcript blobs.
    public static func fromToolTranscript(_ transcript: String) -> [ChatArtifact] {
        guard transcript.contains("share_artifact") else { return [] }
        var out: [ChatArtifact] = []
        var search = transcript[...]
        while let start = search.firstIndex(of: "{") {
            let candidate = String(search[start...])
            if let art = fromShareArtifactToolResult(candidate) {
                out.append(art)
            }
            search = search[search.index(after: start)...]
        }
        return out
    }

    private static func firstJSONObject(in text: String) -> [String: Any]? {
        let slice: String
        if let start = text.firstIndex(of: "{") {
            slice = String(text[start...])
        } else {
            slice = text
        }
        guard let data = slice.data(using: .utf8) else { return nil }
        if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            return obj
        }
        if let end = slice.lastIndex(of: "}"),
           let data2 = String(slice[...end]).data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data2) as? [String: Any]
        {
            return obj
        }
        return nil
    }

    private static func string(_ value: Any?) -> String? {
        guard let s = value as? String else { return nil }
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }

    private static func extractFencedBlocks(from text: String) -> [(language: String, body: String)] {
        guard let regex = try? NSRegularExpression(
            pattern: "```(\\w*)\\s*\\n([\\s\\S]*?)```",
            options: []
        ) else { return [] }
        let ns = text as NSString
        let matches = regex.matches(in: text, options: [], range: NSRange(location: 0, length: ns.length))
        return matches.compactMap { match in
            guard match.numberOfRanges >= 3 else { return nil }
            let lang = ns.substring(with: match.range(at: 1))
            let body = ns.substring(with: match.range(at: 2))
            return (lang, body)
        }
    }
}
