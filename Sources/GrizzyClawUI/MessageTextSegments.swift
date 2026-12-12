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

/// Block-level markdown inside a prose segment: headings, list items and paragraphs.
enum MessageProseBlock: Equatable {
    case paragraph(String)
    case heading(level: Int, text: String)
    case listItem(indent: Int, marker: String, text: String)

    static func parse(_ text: String) -> [MessageProseBlock] {
        var out: [MessageProseBlock] = []
        var para: [Substring] = []

        func flush() {
            let joined = para.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if !joined.isEmpty { out.append(.paragraph(joined)) }
            para.removeAll()
        }

        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let leading = line.prefix(while: { $0 == " " || $0 == "\t" })
            let indent = leading.reduce(0) { $0 + ($1 == "\t" ? 4 : 1) } / 2
            let body = line.dropFirst(leading.count)

            let hashes = body.prefix(while: { $0 == "#" }).count
            if (1...6).contains(hashes), body.dropFirst(hashes).first == " " {
                flush()
                out.append(.heading(level: hashes, text: body.dropFirst(hashes + 1).trimmingCharacters(in: .whitespaces)))
                continue
            }
            if let bullet = body.first, "-*+".contains(bullet), body.dropFirst().first == " " {
                flush()
                out.append(.listItem(indent: indent, marker: "•", text: body.dropFirst(2).trimmingCharacters(in: .whitespaces)))
                continue
            }
            let digits = body.prefix(while: { $0.isNumber })
            if !digits.isEmpty, digits.count <= 3 {
                let rest = body.dropFirst(digits.count)
                if let sep = rest.first, sep == "." || sep == ")", rest.dropFirst().first == " " {
                    flush()
                    out.append(.listItem(indent: indent, marker: "\(digits).", text: rest.dropFirst(2).trimmingCharacters(in: .whitespaces)))
                    continue
                }
            }
            if body.trimmingCharacters(in: .whitespaces).isEmpty {
                flush()
            } else {
                para.append(line)
            }
        }
        flush()
        return out
    }
}
