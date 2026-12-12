import Foundation

/// Splits assistant text into prose and fenced code blocks so each part is drawn once
/// (replaces the old overlay that re-rendered the whole message on top of itself).
enum MessageTextSegment: Equatable {
    case prose(String)
    case code(language: String, body: String)

    static func parse(_ text: String) -> [MessageTextSegment] {
        var out: [MessageTextSegment] = []
        var prose: [Substring] = []
        var code: [Substring] = []
        var language = ""
        var inCode = false

        func flushProse() {
            let joined = prose.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if !joined.isEmpty { out.append(.prose(joined)) }
            prose.removeAll()
        }
        func flushCode() {
            let joined = code.joined(separator: "\n").trimmingCharacters(in: .newlines)
            if !joined.isEmpty { out.append(.code(language: language, body: joined)) }
            code.removeAll()
        }

        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") {
                if inCode {
                    flushCode()
                    inCode = false
                } else {
                    flushProse()
                    language = String(trimmed.drop(while: { $0 == "`" })).trimmingCharacters(in: .whitespaces)
                    inCode = true
                }
            } else if inCode {
                code.append(line)
            } else {
                prose.append(line)
            }
        }
        // An unclosed fence (still streaming) renders as code to the end.
        if inCode { flushCode() } else { flushProse() }
        return out
    }
}

extension MessageTextSegment {
    /// Inline markdown (bold, italic, `code`, links) with line breaks preserved; falls back to plain text.
    static func inlineMarkdown(_ text: String) -> AttributedString {
        var options = AttributedString.MarkdownParsingOptions()
        options.interpretedSyntax = .inlineOnlyPreservingWhitespace
        options.failurePolicy = .returnPartiallyParsedIfPossible
        return (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
    }
}
