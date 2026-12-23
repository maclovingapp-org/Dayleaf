import Foundation

/// The block a Markdown line starts. Dayleaf's Markdown is line based: every block construct is decided by its
/// own line, so the editor can restyle one paragraph at a time while typing.
public enum LineKind: Equatable, Sendable {
    case body
    case heading(level: Int)
    case bullet
    case ordered(number: Int)
    case checklist(checked: Bool)
    case quote
    case attachment(id: UUID, caption: String)
    case rule
}

/// One classified line, with UTF-16 ranges relative to the start of the line.
public struct LineInfo: Equatable, Sendable {
    public var kind: LineKind
    /// The syntax at the start of the line ("## ", "- [ ] ", "> "). Empty for body text.
    public var markerRange: NSRange
    /// For checklists: the "[ ]" or "[x]" box itself, which the editor makes clickable.
    public var boxRange: NSRange?
    /// The indentation before the marker, in UTF-16 units.
    public var indent: Int
}

public enum MarkdownLine {
    /// Classifies a single line (without its line break).
    public static func classify(_ line: String) -> LineInfo {
        classify(line as NSString)
    }

    public static func classify(_ line: NSString) -> LineInfo {
        let length = line.length
        var i = 0
        while i < length, isSpace(line.character(at: i)) { i += 1 }
        let indent = i
        let none = LineInfo(kind: .body, markerRange: NSRange(location: 0, length: 0), boxRange: nil, indent: indent)
        guard i < length else { return none }
        let c = line.character(at: i)

        // Attachment: ![caption](attachment:UUID) alone on its line.
        if c == 0x21, let ref = AttachmentMarkup.parseLine(line as String) {
            return LineInfo(kind: .attachment(id: ref.id, caption: ref.caption),
                            markerRange: NSRange(location: 0, length: length), boxRange: nil, indent: 0)
        }
        // Heading: 1 to 6 '#' then a space.
        if c == 0x23 {
            var j = i
            while j < length, line.character(at: j) == 0x23 { j += 1 }
            let level = j - i
            if level <= 6, j < length, line.character(at: j) == 0x20 {
                return LineInfo(kind: .heading(level: level), markerRange: NSRange(location: i, length: j - i + 1),
                                boxRange: nil, indent: indent)
            }
            return none
        }
        // Quote.
        if c == 0x3E {
            var end = i + 1
            if end < length, line.character(at: end) == 0x20 { end += 1 }
            return LineInfo(kind: .quote, markerRange: NSRange(location: i, length: end - i), boxRange: nil, indent: indent)
        }
        // Bullets and checklists: "- ", "* ", "+ ", optionally followed by "[ ] " or "[x] ".
        if c == 0x2D || c == 0x2A || c == 0x2B {
            // A thematic break: "---" or "***" alone.
            if indent == 0, length >= 3 {
                let trimmed = (line as String).trimmingCharacters(in: .whitespaces)
                if trimmed.count >= 3, Set(trimmed).count == 1, trimmed.first == "-" || trimmed.first == "*" {
                    return LineInfo(kind: .rule, markerRange: NSRange(location: 0, length: length), boxRange: nil, indent: 0)
                }
            }
            guard i + 1 < length, line.character(at: i + 1) == 0x20 else {
                // "-" alone at the end of a line is an empty bullet while typing.
                if i + 1 == length {
                    return LineInfo(kind: .bullet, markerRange: NSRange(location: i, length: 1), boxRange: nil, indent: indent)
                }
                return none
            }
            let afterMarker = i + 2
            if afterMarker + 3 <= length,
               line.character(at: afterMarker) == 0x5B,
               line.character(at: afterMarker + 2) == 0x5D {
                let mark = line.character(at: afterMarker + 1)
                if mark == 0x20 || mark == 0x78 || mark == 0x58 {
                    var end = afterMarker + 3
                    if end < length, line.character(at: end) == 0x20 { end += 1 }
                    return LineInfo(kind: .checklist(checked: mark != 0x20),
                                    markerRange: NSRange(location: i, length: end - i),
                                    boxRange: NSRange(location: afterMarker, length: 3), indent: indent)
                }
            }
            return LineInfo(kind: .bullet, markerRange: NSRange(location: i, length: 2), boxRange: nil, indent: indent)
        }
        // Ordered: digits then ". " or ") ".
        if isDigit(c) {
            var j = i
            while j < length, j - i < 9, isDigit(line.character(at: j)) { j += 1 }
            if j < length, line.character(at: j) == 0x2E || line.character(at: j) == 0x29 {
                if j + 1 < length, line.character(at: j + 1) == 0x20 {
                    let number = Int(line.substring(with: NSRange(location: i, length: j - i))) ?? 1
                    return LineInfo(kind: .ordered(number: number), markerRange: NSRange(location: i, length: j - i + 2),
                                    boxRange: nil, indent: indent)
                }
            }
        }
        return none
    }

    /// What a new line should start with after Return on `line`, or nil when the list should end
    /// (Return on an empty item) or the line is not a list.
    public static func continuation(after line: String) -> Continuation {
        let info = classify(line)
        let ns = line as NSString
        let content = ns.substring(from: min(ns.length, info.markerRange.location + info.markerRange.length))
            .trimmingCharacters(in: .whitespaces)
        let indent = String(repeating: " ", count: info.indent)
        switch info.kind {
        case .bullet:
            let marker = ns.substring(with: NSRange(location: info.indent, length: 1))
            return content.isEmpty ? .endList : .continueWith(indent + marker + " ")
        case .checklist:
            let marker = ns.substring(with: NSRange(location: info.indent, length: 1))
            return content.isEmpty ? .endList : .continueWith(indent + marker + " [ ] ")
        case let .ordered(number):
            let separator = ns.substring(with: NSRange(location: info.markerRange.location + info.markerRange.length - 2, length: 1))
            return content.isEmpty ? .endList : .continueWith(indent + "\(number + 1)\(separator) ")
        case .quote:
            return content.isEmpty ? .endList : .continueWith(indent + "> ")
        default:
            return .none
        }
    }

    public enum Continuation: Equatable, Sendable {
        case none
        case endList
        case continueWith(String)
    }

    @inline(__always) static func isSpace(_ c: unichar) -> Bool { c == 0x20 || c == 0x09 }
    @inline(__always) static func isDigit(_ c: unichar) -> Bool { c >= 0x30 && c <= 0x39 }
}

/// Inline styles inside one line.
public struct InlineSpan: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case bold
        case italic
        case boldItalic
        case code
        case strikethrough
        case link(url: String)
    }

    public var kind: Kind
    /// The whole span, markers included.
    public var range: NSRange
    /// The visible text inside the markers.
    public var contentRange: NSRange
    /// The syntax characters (e.g. the two "**", or "[", "](url)").
    public var markerRanges: [NSRange]
}

public enum MarkdownInline {
    /// Finds inline spans in a line of text. Ranges are UTF-16 offsets into `line`.
    public static func spans(in line: NSString, from start: Int = 0) -> [InlineSpan] {
        var spans: [InlineSpan] = []
        let length = line.length
        var i = start
        while i < length {
            let c = line.character(at: i)
            switch c {
            case 0x5C: // backslash escape
                i += 2
                continue
            case 0x60: // `code`
                if let close = find(0x60, in: line, from: i + 1, to: length), close > i + 1 {
                    spans.append(InlineSpan(kind: .code, range: NSRange(location: i, length: close - i + 1),
                                            contentRange: NSRange(location: i + 1, length: close - i - 1),
                                            markerRanges: [NSRange(location: i, length: 1), NSRange(location: close, length: 1)]))
                    i = close + 1
                    continue
                }
            case 0x5B: // [text](url)
                if let span = link(in: line, at: i, length: length) {
                    spans.append(span)
                    i = span.range.location + span.range.length
                    continue
                }
            case 0x2A, 0x5F: // * or _
                if let span = emphasis(in: line, at: i, length: length, marker: c) {
                    spans.append(span)
                    i = span.range.location + span.range.length
                    continue
                }
            case 0x7E: // ~~strike~~
                if i + 1 < length, line.character(at: i + 1) == 0x7E,
                   let close = findPair(0x7E, in: line, from: i + 2, to: length), close > i + 2 {
                    spans.append(InlineSpan(kind: .strikethrough, range: NSRange(location: i, length: close + 2 - i),
                                            contentRange: NSRange(location: i + 2, length: close - i - 2),
                                            markerRanges: [NSRange(location: i, length: 2), NSRange(location: close, length: 2)]))
                    i = close + 2
                    continue
                }
            case 0x68: // bare http(s):// URL
                if let span = bareURL(in: line, at: i, length: length) {
                    spans.append(span)
                    i = span.range.location + span.range.length
                    continue
                }
            default:
                break
            }
            i += 1
        }
        return spans
    }

    private static func find(_ char: unichar, in line: NSString, from: Int, to: Int) -> Int? {
        var j = from
        while j < to {
            if line.character(at: j) == char { return j }
            j += 1
        }
        return nil
    }

    private static func findPair(_ char: unichar, in line: NSString, from: Int, to: Int) -> Int? {
        var j = from
        while j + 1 < to {
            if line.character(at: j) == char, line.character(at: j + 1) == char { return j }
            j += 1
        }
        return nil
    }

    private static func emphasis(in line: NSString, at i: Int, length: Int, marker: unichar) -> InlineSpan? {
        var run = 0
        while i + run < length, line.character(at: i + run) == marker, run < 3 { run += 1 }
        let contentStart = i + run
        guard contentStart < length, !MarkdownLine.isSpace(line.character(at: contentStart)) else { return nil }
        // Underscores inside words (snake_case) are not emphasis.
        if marker == 0x5F, i > 0, isWordChar(line.character(at: i - 1)) { return nil }
        // Find the closing run of the same length.
        var j = contentStart + 1
        while j + run <= length {
            var matches = true
            for k in 0..<run where line.character(at: j + k) != marker { matches = false; break }
            if matches, !MarkdownLine.isSpace(line.character(at: j - 1)) {
                let after = j + run
                if after < length, line.character(at: after) == marker { j += 1; continue }
                if marker == 0x5F, after < length, isWordChar(line.character(at: after)) { j += 1; continue }
                let kind: InlineSpan.Kind = run == 1 ? .italic : (run == 2 ? .bold : .boldItalic)
                return InlineSpan(kind: kind, range: NSRange(location: i, length: after - i),
                                  contentRange: NSRange(location: contentStart, length: j - contentStart),
                                  markerRanges: [NSRange(location: i, length: run), NSRange(location: j, length: run)])
            }
            j += 1
        }
        return nil
    }

    private static func link(in line: NSString, at i: Int, length: Int) -> InlineSpan? {
        // Not an image or attachment: "![" is handled as a block.
        if i > 0, line.character(at: i - 1) == 0x21 { return nil }
        guard let closeBracket = find(0x5D, in: line, from: i + 1, to: length),
              closeBracket + 1 < length, line.character(at: closeBracket + 1) == 0x28,
              let closeParen = find(0x29, in: line, from: closeBracket + 2, to: length) else { return nil }
        let url = line.substring(with: NSRange(location: closeBracket + 2, length: closeParen - closeBracket - 2))
        guard !url.isEmpty, !url.contains(" ") else { return nil }
        return InlineSpan(kind: .link(url: url), range: NSRange(location: i, length: closeParen - i + 1),
                          contentRange: NSRange(location: i + 1, length: closeBracket - i - 1),
                          markerRanges: [NSRange(location: i, length: 1),
                                         NSRange(location: closeBracket, length: closeParen - closeBracket + 1)])
    }

    private static func bareURL(in line: NSString, at i: Int, length: Int) -> InlineSpan? {
        let rest = length - i
        guard rest > 8 else { return nil }
        let head = line.substring(with: NSRange(location: i, length: min(8, rest))).lowercased()
        guard head.hasPrefix("http://") || head.hasPrefix("https://") else { return nil }
        if i > 0, isWordChar(line.character(at: i - 1)) { return nil }
        var j = i
        while j < length {
            let c = line.character(at: j)
            if c == 0x20 || c == 0x09 || c == 0x3C || c == 0x3E || c == 0x22 { break }
            j += 1
        }
        // Trailing punctuation belongs to the sentence.
        while j > i, [0x2E, 0x2C, 0x3B, 0x3A, 0x21, 0x3F, 0x29].contains(line.character(at: j - 1)) { j -= 1 }
        let range = NSRange(location: i, length: j - i)
        return InlineSpan(kind: .link(url: line.substring(with: range)), range: range, contentRange: range, markerRanges: [])
    }

    @inline(__always) static func isWordChar(_ c: unichar) -> Bool {
        (c >= 0x30 && c <= 0x39) || (c >= 0x41 && c <= 0x5A) || (c >= 0x61 && c <= 0x7A) || c > 0x7F
    }
}

/// `![caption](attachment:<UUID>)`: how an entry's Markdown refers to its photos and files.
public enum AttachmentMarkup {
    public static let scheme = "attachment:"

    public struct Reference: Equatable, Sendable {
        public var id: UUID
        public var caption: String
    }

    public static func markup(id: UUID, caption: String) -> String {
        "![\(escapeCaption(caption))](\(scheme)\(id.uuidString))"
    }

    public static func escapeCaption(_ caption: String) -> String {
        caption.replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "]", with: "\\]")
    }

    public static func unescapeCaption(_ caption: String) -> String {
        caption.replacingOccurrences(of: "\\]", with: "]")
    }

    /// Parses a line that is exactly one attachment reference (surrounding spaces allowed).
    public static func parseLine(_ line: String) -> Reference? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.hasPrefix("!["), trimmed.hasSuffix(")") else { return nil }
        guard let marker = trimmed.range(of: "](\(scheme)", options: .backwards) else { return nil }
        let caption = String(trimmed[trimmed.index(trimmed.startIndex, offsetBy: 2)..<marker.lowerBound])
        let idText = trimmed[marker.upperBound..<trimmed.index(before: trimmed.endIndex)]
        guard let id = UUID(uuidString: String(idText)) else { return nil }
        return Reference(id: id, caption: unescapeCaption(caption))
    }

    /// Every attachment reference in a body, in order.
    public static func references(in body: String) -> [Reference] {
        guard body.contains(scheme) else { return [] }
        var result: [Reference] = []
        body.enumerateLines { line, _ in
            if let ref = parseLine(line) { result.append(ref) }
        }
        return result
    }

    /// Rewrites every attachment reference with `transform` (used by export to point at real files).
    public static func rewrite(_ body: String, _ transform: (Reference) -> String) -> String {
        guard body.contains(scheme) else { return body }
        let lines = body.components(separatedBy: "\n").map { line -> String in
            if let ref = parseLine(line) { return transform(ref) }
            return line
        }
        return lines.joined(separator: "\n")
    }
}

/// Plain text derived from Markdown: titles, snippets, word counts and search text.
public enum MarkdownText {
    /// The first line with text, without its Markdown syntax.
    public static func title(of body: String) -> String {
        var title = ""
        body.enumerateLines { line, stop in
            let plain = plainLine(line)
            if !plain.isEmpty {
                title = plain
                stop = true
            }
        }
        return String(title.prefix(120))
    }

    /// A short run of plain text for lists.
    public static func snippet(of body: String, skippingTitle: Bool, limit: Int = 220) -> String {
        var parts: [String] = []
        var count = 0
        var skipped = !skippingTitle
        body.enumerateLines { line, stop in
            let plain = plainLine(line)
            guard !plain.isEmpty else { return }
            if !skipped { skipped = true; return }
            parts.append(plain)
            count += plain.count + 1
            if count >= limit { stop = true }
        }
        let joined = parts.joined(separator: " ")
        return joined.count > limit ? String(joined.prefix(limit)) : joined
    }

    /// One line without block markers, inline markers or attachment references.
    public static func plainLine(_ line: String) -> String {
        let ns = line as NSString
        let info = MarkdownLine.classify(ns)
        switch info.kind {
        case let .attachment(_, caption): return caption.trimmingCharacters(in: .whitespaces)
        case .rule: return ""
        default: break
        }
        let start = info.markerRange.location + info.markerRange.length
        let spans = MarkdownInline.spans(in: ns, from: start)
        var result = ""
        var cursor = start
        for span in spans {
            if span.range.location > cursor {
                result += ns.substring(with: NSRange(location: cursor, length: span.range.location - cursor))
            }
            result += ns.substring(with: span.contentRange)
            cursor = span.range.location + span.range.length
        }
        if cursor < ns.length { result += ns.substring(from: cursor) }
        return unescape(result).trimmingCharacters(in: .whitespaces)
    }

    /// All the text of a body as plain text, one line per line.
    public static func plainText(of body: String) -> String {
        var lines: [String] = []
        body.enumerateLines { line, _ in lines.append(plainLine(line)) }
        return lines.joined(separator: "\n")
    }

    public static func wordCount(of body: String) -> Int {
        var count = 0
        var inWord = false
        for scalar in body.unicodeScalars {
            let isLetter = CharacterSet.alphanumerics.contains(scalar)
            if isLetter, !inWord { count += 1 }
            inWord = isLetter || scalar == "'" && inWord
        }
        return count
    }

    /// Removes Markdown backslash escapes ("\*" becomes "*").
    public static func unescape(_ text: String) -> String {
        guard text.contains("\\") else { return text }
        var result = ""
        var escaping = false
        for ch in text {
            if escaping {
                if !"\\`*_{}[]()#+-.!>~|".contains(ch) { result.append("\\") }
                result.append(ch)
                escaping = false
            } else if ch == "\\" {
                escaping = true
            } else {
                result.append(ch)
            }
        }
        if escaping { result.append("\\") }
        return result
    }
}
