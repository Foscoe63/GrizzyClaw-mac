import Foundation

private extension String {
    /// Avoids `String.index(after:)` traps when the index is already `endIndex`.
    func safeIndex(after index: Index) -> Index? {
        guard index < endIndex else { return nil }
        return self.index(after: index)
    }

    /// Avoids `String.index(before:)` traps when the index is already `startIndex`.
    func safeIndex(before index: Index) -> Index? {
        guard index > startIndex else { return nil }
        return self.index(before: index)
    }
}

/// Mirrors `grizzyclaw/agent/command_parsers.py` `find_json_blocks` for `TOOL_CALL` and balanced `{…}` extraction.
public enum ToolCallCommandParsing {
    /// Some models emit `@server.tool {…}` instead of `TOOL_CALL = { "mcp", "tool", "arguments" }`.
    private static let atMentionToolCall = try! NSRegularExpression(
        pattern: #"@([a-zA-Z0-9_.-]+)\.([a-zA-Z0-9_.-]+)\s*\{"#,
        options: []
    )

    /// Local models often omit `TOOL_CALL =` and emit `{"mcp":...}` (sometimes after junk like `commentary to=…json`).
    private static let looseMcpJsonStart = try! NSRegularExpression(
        pattern: #"\{\s*"mcp"\s*:"#,
        options: [.caseInsensitive]
    )

    /// Bundled **MLX** (and some other local) models often emit routing in the prefix and **only** argument JSON: `commentary to=ddg-search[id=x].search json{"query":"…"}`.
    private static let commentaryRoutedArgs = try! NSRegularExpression(
        pattern: #"(?i)commentary\s+to=([a-zA-Z0-9_.-]+)(?:\[[^\]]*\])?\.([a-zA-Z0-9_.-]+)\s+(?:(?:json|arguments)\s*)?\{"#,
        options: []
    )

    /// Same intent as ``commentaryRoutedArgs``, but some models use ` tool=search ` instead of `.search` before `{…}`.
    private static let commentaryRoutedToolEqualsArgs = try! NSRegularExpression(
        pattern: #"(?i)commentary\s+to=([a-zA-Z0-9_.-]+)(?:\[[^\]]*\])?\s+tool=([a-zA-Z0-9_.-]+)\s+(?:(?:json|arguments)\s*)?\{"#,
        options: []
    )

    /// Some models emit only the server route and args object: `commentary to=ddg-search json{"query":"…"}`.
    private static let commentaryRoutedServerOnlyArgs = try! NSRegularExpression(
        pattern: #"(?i)commentary\s+to=([a-zA-Z0-9_.-]+)(?:\[[^\]]*\])?\s+(?:(?:json|arguments)\s*)?\{"#,
        options: []
    )

    /// Local models sometimes emit invalid JSON keys like `"arguments\":` instead of `"arguments":`, which breaks brace balancing and parsing.
    private static let escapedKeyBeforeColon = try! NSRegularExpression(
        pattern: #""([a-zA-Z_][a-zA-Z0-9_]*)\\"\s*:"#,
        options: []
    )
    /// e.g. `"arguments":{"}"}` or `"arguments":{"}"}"` from gpt-oss / MLX models.
    private static let brokenEmptyArgumentsObject = try! NSRegularExpression(
        pattern: #""arguments"\s*:\s*\{\s*"\s*[^"]*"\s*\}\s*"\s*\}"#,
        options: []
    )
    private static let brokenEmptyArgumentsObjectNoTrailingQuote = try! NSRegularExpression(
        pattern: #""arguments"\s*:\s*\{\s*"\s*[^"]*"\s*\}"#,
        options: []
    )
    private static let mcpFieldRegex = try! NSRegularExpression(
        pattern: #""mcp"\s*:\s*"([^"]+)""#,
        options: [.caseInsensitive]
    )
    private static let toolFieldRegex = try! NSRegularExpression(
        pattern: #""tool"\s*:\s*"([^"]+)""#,
        options: [.caseInsensitive]
    )

    /// Fixes common local-model JSON typos before extraction or parsing.
    public static func sanitizeToolCallJsonFragment(_ text: String) -> String {
        let ns = text as NSString
        var s = escapedKeyBeforeColon.stringByReplacingMatches(
            in: text,
            options: [],
            range: NSRange(location: 0, length: ns.length),
            withTemplate: "\"$1\":"
        )
        let sNs = s as NSString
        s = brokenEmptyArgumentsObject.stringByReplacingMatches(
            in: s,
            options: [],
            range: NSRange(location: 0, length: sNs.length),
            withTemplate: "\"arguments\": {}"
        )
        let sNs2 = s as NSString
        s = brokenEmptyArgumentsObjectNoTrailingQuote.stringByReplacingMatches(
            in: s,
            options: [],
            range: NSRange(location: 0, length: sNs2.length),
            withTemplate: "\"arguments\": {}"
        )
        return s
    }

    /// Repairs a single `{…}` tool-call body for parsing (sanitizes keys and broken empty `arguments` objects).
    public static func repairToolCallJsonBody(_ body: String) -> String {
        sanitizeToolCallJsonFragment(body)
    }

    /// Parses a tool-call JSON object body, falling back to regex extraction when JSON is still invalid.
    public static func parseToolCallPayload(_ body: String) -> [String: Any]? {
        let repaired = repairToolCallJsonBody(body)
        if let data = repaired.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            return obj
        }
        return regexExtractToolCallPayload(from: repaired)
    }

    private static func regexExtractToolCallPayload(from body: String) -> [String: Any]? {
        let ns = body as NSString
        let full = NSRange(location: 0, length: ns.length)
        guard let mcpMatch = mcpFieldRegex.firstMatch(in: body, options: [], range: full),
              mcpMatch.numberOfRanges >= 2,
              let toolMatch = toolFieldRegex.firstMatch(in: body, options: [], range: full),
              toolMatch.numberOfRanges >= 2
        else { return nil }
        let mcp = normalizeMcpIdentifier(ns.substring(with: mcpMatch.range(at: 1)))
        let tool = normalizeMcpIdentifier(ns.substring(with: toolMatch.range(at: 1)))
        guard !mcp.isEmpty, !tool.isEmpty else { return nil }

        var args: [String: Any] = [:]
        if let argsRange = body.range(of: "\"arguments\"", options: .caseInsensitive) {
            var i = argsRange.upperBound
            while i < body.endIndex, body[i].isWhitespace { body.formIndex(after: &i) }
            if i < body.endIndex, body[i] == ":" {
                body.formIndex(after: &i)
                while i < body.endIndex, body[i].isWhitespace { body.formIndex(after: &i) }
                if i < body.endIndex, body[i] == "{",
                   let argSpan = extractBalancedBrace(body, start: i),
                   let argData = String(body[argSpan]).data(using: .utf8),
                   let parsed = try? JSONSerialization.jsonObject(with: argData) as? [String: Any] {
                    args = parsed
                }
            }
        }
        return ["mcp": mcp, "tool": tool, "arguments": args]
    }

    /// True when the model attempted a tool call but extraction/parsing may have failed.
    public static func looksLikeToolCallAttempt(in text: String) -> Bool {
        if text.range(of: "TOOL_CALL", options: .caseInsensitive) != nil { return true }
        if text.range(of: "<tool_call", options: .caseInsensitive) != nil { return true }
        if atMentionToolCall.firstMatch(
            in: text,
            options: [],
            range: NSRange(location: 0, length: (text as NSString).length)
        ) != nil { return true }
        return looseMcpJsonStart.firstMatch(
            in: text,
            options: [],
            range: NSRange(location: 0, length: (text as NSString).length)
        ) != nil
    }

    /// Returns JSON object bodies for each `TOOL_CALL = {…}` **plus** any standalone `{"mcp":…,"tool":…}` objects (common with small local models, including MLX).
    public static func findToolCallJsonObjects(in text: String) -> [String] {
        let text = sanitizeToolCallJsonFragment(text)
        var blocks = findExplicitToolCallJsonObjects(in: text)
        for loose in findLooseMcpToolJsonObjects(in: text) {
            if !blocks.contains(loose) {
                blocks.append(loose)
            }
        }
        for syn in findCommentaryRoutedSyntheticJsonObjects(in: text) {
            if !blocks.contains(syn) {
                blocks.append(syn)
            }
        }
        for at in findAtMentionToolCallJsonObjects(in: text) {
            if !blocks.contains(at) {
                blocks.append(at)
            }
        }
        for fallback in findRegexFallbackToolCallJsonObjects(in: text) {
            if !blocks.contains(fallback) {
                blocks.append(fallback)
            }
        }
        for xml in findXmlToolCallJsonObjects(in: text) {
            if !blocks.contains(xml) {
                blocks.append(xml)
            }
        }
        return blocks
    }

    /// Some chat models emit XML-style `<tool_call>{…}</tool_call>` instead of `TOOL_CALL = {…}`.
    private static func findXmlToolCallJsonObjects(in text: String) -> [String] {
        let openTag = "<tool_call>"
        let closeTag = "</tool_call>"
        var out: [String] = []
        var searchRange = text.startIndex..<text.endIndex
        while let open = text.range(of: openTag, options: .caseInsensitive, range: searchRange) {
            guard let close = text.range(
                of: closeTag,
                options: .caseInsensitive,
                range: open.upperBound..<text.endIndex
            ) else { break }
            let inner = String(text[open.upperBound..<close.lowerBound])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !inner.isEmpty {
                if let brace = inner.firstIndex(of: "{"),
                   let pair = extractBalancedBrace(inner, start: brace)
                {
                    let body = repairToolCallJsonBody(String(inner[pair]))
                    if isPlausibleMcpToolPayload(body) || regexExtractToolCallPayload(from: body) != nil {
                        if !out.contains(body) { out.append(body) }
                    }
                } else if let payload = regexExtractToolCallPayload(from: inner),
                          let json = safeJSONString(from: payload)
                {
                    if !out.contains(json) { out.append(json) }
                }
            }
            guard let next = text.safeIndex(after: close.upperBound) else { break }
            searchRange = next..<text.endIndex
        }
        return out
    }

    /// When brace extraction fails, still recover `mcp`/`tool` from a TOOL_CALL line via regex.
    private static func findRegexFallbackToolCallJsonObjects(in text: String) -> [String] {
        let sanitized = sanitizeToolCallJsonFragment(text)
        var out: [String] = []
        let prefix = "TOOL_CALL"
        var searchRange = sanitized.startIndex..<sanitized.endIndex
        while let r = sanitized.range(of: prefix, options: .caseInsensitive, range: searchRange) {
            let tail = sanitized[r.lowerBound...]
            let line = tail.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? String(tail)
            guard let brace = line.firstIndex(of: "{") else {
                guard let next = sanitized.safeIndex(after: r.lowerBound) else { break }
                searchRange = next..<sanitized.endIndex
                continue
            }
            let chunk = String(line[brace...])
            if let pair = extractBalancedBrace(chunk, start: chunk.startIndex),
               isPlausibleMcpToolPayload(repairToolCallJsonBody(String(chunk[pair]))) {
                guard let next = sanitized.safeIndex(after: r.lowerBound) else { break }
                searchRange = next..<sanitized.endIndex
                continue
            }
            if let payload = regexExtractToolCallPayload(from: chunk),
               let json = safeJSONString(from: payload),
               !out.contains(json) {
                out.append(json)
            }
            guard let next = sanitized.safeIndex(after: r.lowerBound) else { break }
            searchRange = next..<sanitized.endIndex
        }
        return out
    }

    private static let commentaryRoutedPatterns: [NSRegularExpression] = [
        commentaryRoutedArgs,
        commentaryRoutedToolEqualsArgs,
    ]

    /// Strips `[id=…]` / bracket suffixes models hallucinate after MCP server names (e.g. `ddg-search[id=8F800K]`).
    public static func normalizeMcpIdentifier(_ raw: String) -> String {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let i = t.firstIndex(of: "[") else { return t }
        return String(t[..<i]).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Builds `{"mcp","tool","arguments"}` from `@server.tool { … }` when the model omits TOOL_CALL wrapper.
    private static func findAtMentionToolCallJsonObjects(in text: String) -> [String] {
        var out: [String] = []
        let ns = text as NSString
        let full = NSRange(location: 0, length: ns.length)
        atMentionToolCall.enumerateMatches(in: text, options: [], range: full) { match, _, _ in
            guard let match, match.numberOfRanges >= 3,
                  let mcpR = Range(match.range(at: 1), in: text),
                  let toolR = Range(match.range(at: 2), in: text),
                  let fullR = Range(match.range(at: 0), in: text)
            else { return }
            guard let braceStart = text.safeIndex(before: fullR.upperBound),
                  braceStart < text.endIndex, text[braceStart] == "{"
            else { return }
            guard let argRange = extractBalancedBrace(text, start: braceStart) else { return }
            let argsRaw = String(text[argRange])
            guard let argsData = argsRaw.data(using: .utf8),
                  let argsObj = try? JSONSerialization.jsonObject(with: argsData),
                  let argsDict = argsObj as? [String: Any]
            else { return }
            let mcp = normalizeMcpIdentifier(String(text[mcpR]))
            let tool = normalizeMcpIdentifier(String(text[toolR]))
            guard !mcp.isEmpty, !tool.isEmpty else { return }
            let wrapper: [String: Any] = ["mcp": mcp, "tool": tool, "arguments": argsDict]
            guard let wstr = safeJSONString(from: wrapper) else { return }
            if !out.contains(wstr) {
                out.append(wstr)
            }
        }
        return out
    }

    /// Returns JSON object bodies (inside `{`…`}`) for each `TOOL_CALL = {` occurrence.
    private static func findExplicitToolCallJsonObjects(in text: String) -> [String] {
        let prefix = "TOOL_CALL"
        var blocks: [String] = []
        var searchRange = text.startIndex..<text.endIndex
        while let r = text.range(of: prefix, options: .caseInsensitive, range: searchRange, locale: nil) {
            let afterPrefix = text.index(r.upperBound, offsetBy: 0, limitedBy: text.endIndex) ?? text.endIndex
            guard let eqRange = text.range(of: "=", range: afterPrefix..<text.endIndex) else {
                guard let next = text.safeIndex(after: r.upperBound) else { break }
                searchRange = next..<text.endIndex
                continue
            }
            guard var i = text.safeIndex(after: eqRange.upperBound) else {
                guard let next = text.safeIndex(after: r.upperBound) else { break }
                searchRange = next..<text.endIndex
                continue
            }
            while i < text.endIndex, text[i].isWhitespace { text.formIndex(after: &i) }
            if i < text.endIndex, text[i..<text.endIndex].hasPrefix("```") {
                if let fence = text[i...].firstIndex(of: "\n"), let afterFence = text.safeIndex(after: fence) {
                    i = afterFence
                }
            }
            while i < text.endIndex, text[i].isWhitespace { text.formIndex(after: &i) }
            guard i < text.endIndex, text[i] == "{" else {
                guard let next = text.safeIndex(after: r.upperBound) else { break }
                searchRange = next..<text.endIndex
                continue
            }
            if let pair = extractBalancedBrace(text, start: i) {
                blocks.append(String(text[pair]))
            }
            guard let next = text.safeIndex(after: r.upperBound) else { break }
            searchRange = next..<text.endIndex
        }
        return blocks
    }

    /// Builds `{"mcp","tool","arguments"}` from `commentary to=server[id].tool json{ ... }` or `commentary to=server[id] tool=tool json{ ... }` when the model omits mcp/tool keys.
    private static func findCommentaryRoutedSyntheticJsonObjects(in text: String) -> [String] {
        var out: [String] = []
        for pattern in commentaryRoutedPatterns {
            appendCommentarySyntheticJsonObjects(pattern: pattern, text: text, into: &out)
        }
        appendCommentaryServerOnlySyntheticJsonObjects(text: text, into: &out)
        return out
    }

    private static func appendCommentarySyntheticJsonObjects(
        pattern: NSRegularExpression,
        text: String,
        into out: inout [String]
    ) {
        let ns = text as NSString
        let full = NSRange(location: 0, length: ns.length)
        pattern.enumerateMatches(in: text, options: [], range: full) { match, _, _ in
            guard let match, match.numberOfRanges >= 3,
                  let mcpR = Range(match.range(at: 1), in: text),
                  let toolR = Range(match.range(at: 2), in: text),
                  let fullR = Range(match.range(at: 0), in: text)
            else { return }
            guard let braceStart = text.safeIndex(before: fullR.upperBound),
                  braceStart < text.endIndex, text[braceStart] == "{"
            else { return }
            guard let argRange = extractBalancedBrace(text, start: braceStart) else { return }
            let argsRaw = String(text[argRange])
            guard let argsData = argsRaw.data(using: .utf8),
                  let argsObj = try? JSONSerialization.jsonObject(with: argsData),
                  let argsDict = argsObj as? [String: Any]
            else { return }
            let mcp = normalizeMcpIdentifier(String(text[mcpR]))
            let tool = normalizeMcpIdentifier(String(text[toolR]))
            guard !mcp.isEmpty, !tool.isEmpty else { return }
            let wrapper: [String: Any] = ["mcp": mcp, "tool": tool, "arguments": argsDict]
            guard let wstr = safeJSONString(from: wrapper)
            else { return }
            if !out.contains(wstr) {
                out.append(wstr)
            }
        }
    }

    private static func appendCommentaryServerOnlySyntheticJsonObjects(
        text: String,
        into out: inout [String]
    ) {
        let ns = text as NSString
        let full = NSRange(location: 0, length: ns.length)
        commentaryRoutedServerOnlyArgs.enumerateMatches(in: text, options: [], range: full) { match, _, _ in
            guard let match, match.numberOfRanges >= 2,
                  let mcpR = Range(match.range(at: 1), in: text),
                  let fullR = Range(match.range(at: 0), in: text)
            else { return }
            guard let braceStart = text.safeIndex(before: fullR.upperBound),
                  braceStart < text.endIndex, text[braceStart] == "{"
            else { return }
            guard let argRange = extractBalancedBrace(text, start: braceStart) else { return }
            let argsRaw = String(text[argRange])
            guard let argsData = argsRaw.data(using: .utf8),
                  let argsObj = try? JSONSerialization.jsonObject(with: argsData),
                  let argsDict = argsObj as? [String: Any]
            else { return }
            let mcp = normalizeMcpIdentifier(String(text[mcpR]))
            guard !mcp.isEmpty else { return }
            let wrapper: [String: Any] = ["mcp": mcp, "arguments": argsDict]
            guard let wstr = safeJSONString(from: wrapper)
            else { return }
            if !out.contains(wstr) {
                out.append(wstr)
            }
        }
    }

    private static func findLooseMcpToolJsonObjects(in text: String) -> [String] {
        let ns = text as NSString
        let full = NSRange(location: 0, length: ns.length)
        var blocks: [String] = []
        looseMcpJsonStart.enumerateMatches(in: text, options: [], range: full) { match, _, _ in
            guard let match, match.numberOfRanges >= 1 else { return }
            guard let swiftRange = Range(match.range(at: 0), in: text) else { return }
            let braceStart = swiftRange.lowerBound
            guard let pair = extractBalancedBrace(text, start: braceStart) else { return }
            let body = String(text[pair])
            guard isPlausibleMcpToolPayload(body) else { return }
            if !blocks.contains(body) {
                blocks.append(body)
            }
        }
        return blocks
    }

    private static func isPlausibleMcpToolPayload(_ body: String) -> Bool {
        guard let data = body.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return false }
        guard let mcp = obj["mcp"] as? String, let tool = obj["tool"] as? String else { return false }
        return !mcp.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !tool.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Removes `TOOL_CALL = {…}` blocks (and optional leading `**`) so the bubble matches Python `strip_response_blocks` for tools.
    public static func stripToolCallBlocks(_ text: String) -> String {
        let trimmed = stripMisformattedToolCallPreamble(sanitizeToolCallJsonFragment(text))
        let prefix = "TOOL_CALL"
        var ranges: [Range<String.Index>] = []
        var searchRange = trimmed.startIndex..<trimmed.endIndex
        while let r = trimmed.range(of: prefix, options: .caseInsensitive, range: searchRange, locale: nil) {
            var blockStart = r.lowerBound
            if blockStart > trimmed.startIndex {
                let back = trimmed.index(blockStart, offsetBy: -2, limitedBy: trimmed.startIndex) ?? trimmed.startIndex
                let slice = trimmed[back..<blockStart]
                if slice.hasSuffix("**") {
                    blockStart = back
                }
            }
            let afterPrefix = r.upperBound
            guard let eqRange = trimmed.range(of: "=", range: afterPrefix..<trimmed.endIndex) else {
                guard let next = trimmed.safeIndex(after: r.upperBound) else { break }
                searchRange = next..<trimmed.endIndex
                continue
            }
            guard var i = trimmed.safeIndex(after: eqRange.upperBound) else {
                guard let next = trimmed.safeIndex(after: r.upperBound) else { break }
                searchRange = next..<trimmed.endIndex
                continue
            }
            while i < trimmed.endIndex, trimmed[i].isWhitespace {
                guard let next = trimmed.safeIndex(after: i) else { break }
                i = next
            }
            if i < trimmed.endIndex, trimmed[i..<trimmed.endIndex].hasPrefix("```") {
                if let fence = trimmed[i...].firstIndex(of: "\n"), let afterFence = trimmed.safeIndex(after: fence) {
                    i = afterFence
                }
            }
            while i < trimmed.endIndex, trimmed[i].isWhitespace {
                guard let next = trimmed.safeIndex(after: i) else { break }
                i = next
            }
            guard i < trimmed.endIndex, trimmed[i] == "{" else {
                guard let next = trimmed.safeIndex(after: r.upperBound) else { break }
                searchRange = next..<trimmed.endIndex
                continue
            }
            if let pair = extractBalancedBrace(trimmed, start: i) {
                ranges.append(blockStart..<pair.upperBound)
            }
            guard let next = trimmed.safeIndex(after: r.upperBound) else { break }
            searchRange = next..<trimmed.endIndex
        }
        ranges.append(contentsOf: rangesOfLooseMcpToolJson(in: trimmed))
        ranges.append(contentsOf: rangesOfCommentaryRoutedPreamble(in: trimmed))
        ranges.append(contentsOf: rangesOfAtMentionToolCallBlocks(in: trimmed))
        ranges.append(contentsOf: rangesOfXmlToolCallBlocks(in: trimmed))
        ranges.append(contentsOf: rangesOfOrphanToolCallTags(in: trimmed))
        guard !ranges.isEmpty else { return trimmed.trimmingCharacters(in: .whitespacesAndNewlines) }
        var out = ""
        var pos = trimmed.startIndex
        for rg in ranges.sorted(by: { $0.lowerBound < $1.lowerBound }) {
            if pos < rg.lowerBound {
                out += String(trimmed[pos..<rg.lowerBound])
                pos = rg.upperBound
            } else if pos < rg.upperBound {
                pos = rg.upperBound
            }
        }
        if pos < trimmed.endIndex {
            out += String(trimmed[pos...])
        }
        return out.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Drops `commentary to=…json` style noise before a loose `{"mcp":…}` blob.
    private static func stripMisformattedToolCallPreamble(_ text: String) -> String {
        guard let r = text.range(of: "{\"mcp\"", options: .caseInsensitive) else { return text }
        let head = text[..<r.lowerBound]
        let lower = head.lowercased()
        if lower.contains("commentary") || head.contains("to=") || lower.hasSuffix("json") {
            return String(text[r.lowerBound...])
        }
        return text
    }

    /// Strips `@server.tool {…}` blocks (common local-model format).
    private static func rangesOfAtMentionToolCallBlocks(in text: String) -> [Range<String.Index>] {
        let ns = text as NSString
        let full = NSRange(location: 0, length: ns.length)
        var ranges: [Range<String.Index>] = []
        atMentionToolCall.enumerateMatches(in: text, options: [], range: full) { match, _, _ in
            guard let match, match.numberOfRanges >= 3,
                  let fullR = Range(match.range(at: 0), in: text)
            else { return }
            guard let braceStart = text.safeIndex(before: fullR.upperBound),
                  braceStart < text.endIndex, text[braceStart] == "{"
            else { return }
            guard let argRange = extractBalancedBrace(text, start: braceStart) else { return }
            ranges.append(fullR.lowerBound..<argRange.upperBound)
        }
        return ranges
    }

    /// Strips `commentary to=… .tool json{…}` / `commentary to=… tool=… json{…}` (same span as synthesized tool call).
    private static func rangesOfCommentaryRoutedPreamble(in text: String) -> [Range<String.Index>] {
        let ns = text as NSString
        let full = NSRange(location: 0, length: ns.length)
        var ranges: [Range<String.Index>] = []
        for pattern in commentaryRoutedPatterns {
            pattern.enumerateMatches(in: text, options: [], range: full) { match, _, _ in
                guard let match, match.numberOfRanges >= 3,
                      let fullR = Range(match.range(at: 0), in: text)
                else { return }
                guard let braceStart = text.safeIndex(before: fullR.upperBound),
                      braceStart < text.endIndex, text[braceStart] == "{"
                else { return }
                guard let argRange = extractBalancedBrace(text, start: braceStart) else { return }
                ranges.append(fullR.lowerBound..<argRange.upperBound)
            }
        }
        commentaryRoutedServerOnlyArgs.enumerateMatches(in: text, options: [], range: full) { match, _, _ in
            guard let match, match.numberOfRanges >= 2,
                  let fullR = Range(match.range(at: 0), in: text)
            else { return }
            guard let braceStart = text.safeIndex(before: fullR.upperBound),
                  braceStart < text.endIndex, text[braceStart] == "{"
            else { return }
            guard let argRange = extractBalancedBrace(text, start: braceStart) else { return }
            ranges.append(fullR.lowerBound..<argRange.upperBound)
        }
        return ranges
    }

    /// Strips lone `<tool_call>` / `</tool_call>` lines models emit without JSON (common MLX failure mode).
    private static func rangesOfOrphanToolCallTags(in text: String) -> [Range<String.Index>] {
        var ranges: [Range<String.Index>] = []
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let t = line.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if t == "<tool_call>" || t == "</tool_call>" || t == "<tool_call" || t == "<tool_call/>" {
                ranges.append(line.startIndex..<line.endIndex)
            }
        }
        return ranges
    }

    private static func rangesOfXmlToolCallBlocks(in text: String) -> [Range<String.Index>] {
        let openTag = "<tool_call>"
        let closeTag = "</tool_call>"
        var ranges: [Range<String.Index>] = []
        var searchRange = text.startIndex..<text.endIndex
        while let open = text.range(of: openTag, options: .caseInsensitive, range: searchRange) {
            guard let close = text.range(
                of: closeTag,
                options: .caseInsensitive,
                range: open.upperBound..<text.endIndex
            ) else { break }
            ranges.append(open.lowerBound..<close.upperBound)
            guard let next = text.safeIndex(after: close.upperBound) else { break }
            searchRange = next..<text.endIndex
        }
        return ranges
    }

    private static func rangesOfLooseMcpToolJson(in text: String) -> [Range<String.Index>] {
        let ns = text as NSString
        let full = NSRange(location: 0, length: ns.length)
        var ranges: [Range<String.Index>] = []
        looseMcpJsonStart.enumerateMatches(in: text, options: [], range: full) { match, _, _ in
            guard let match, match.numberOfRanges >= 1 else { return }
            guard let swiftRange = Range(match.range(at: 0), in: text) else { return }
            let braceStart = swiftRange.lowerBound
            guard let pair = extractBalancedBrace(text, start: braceStart),
                  isPlausibleMcpToolPayload(String(text[pair]))
            else { return }
            ranges.append(braceStart..<pair.upperBound)
        }
        return ranges
    }

    private static func safeJSONString(from value: Any) -> String? {
        guard JSONSerialization.isValidJSONObject(value),
              let data = try? JSONSerialization.data(withJSONObject: value),
              let string = String(data: data, encoding: .utf8)
        else { return nil }
        return string
    }

    /// From index of `{`, return range of full `{…}` with string awareness (matches Python `extract_balanced_brace`).
    public static func extractBalancedBrace(_ s: String, start: String.Index) -> Range<String.Index>? {
        guard start < s.endIndex, s[start] == "{" else { return nil }
        var depth = 0
        var i = start
        var inString: Character?
        var escape = false
        while i < s.endIndex {
            let c = s[i]
            if escape {
                escape = false
                s.formIndex(after: &i)
                continue
            }
            if let q = inString {
                if c == "\\" {
                    escape = true
                    s.formIndex(after: &i)
                    continue
                }
                if c == q {
                    inString = nil
                }
                s.formIndex(after: &i)
                continue
            }
            if c == "\"" || c == "'" {
                inString = c
                s.formIndex(after: &i)
                continue
            }
            if c == "{" {
                depth += 1
            } else if c == "}" {
                depth -= 1
                if depth == 0, let end = s.safeIndex(after: i) {
                    return start..<end
                }
            }
            s.formIndex(after: &i)
        }
        return nil
    }
}
