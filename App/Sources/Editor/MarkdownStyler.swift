import AppKit
import DayleafCore

/// Styles Markdown in place: the text stays Markdown (the stored form) and shows formatted as you write.
/// Every construct is line based, so an edit restyles only the paragraphs it touched.
@MainActor
struct MarkdownStyler {
    var scale: CGFloat = 1

    var bodySize: CGFloat { (17 * scale).rounded() }

    var bodyFont: NSFont { Fonts.reading(size: bodySize) }

    func headingFont(_ level: Int) -> NSFont {
        let size: CGFloat = switch level {
        case 1: 28
        case 2: 23
        default: 19
        }
        return Fonts.reading(size: (size * scale).rounded(), weight: .semibold)
    }

    func paragraphStyle(indent: CGFloat = 0, spacingBefore: CGFloat = 0, alignment: NSTextAlignment = .natural) -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.lineHeightMultiple = 1.42
        style.paragraphSpacing = 6 * scale
        style.paragraphSpacingBefore = spacingBefore
        style.headIndent = indent
        style.alignment = alignment
        return style
    }

    var bodyAttributes: [NSAttributedString.Key: Any] {
        [.font: bodyFont, .foregroundColor: DS.Palette.ink, .paragraphStyle: paragraphStyle()]
    }

    /// Restyles every paragraph that intersects `range`.
    func style(_ storage: NSTextStorage, in range: NSRange) {
        let text = storage.string as NSString
        guard text.length > 0 else { return }
        let start = min(range.location, text.length)
        let end = min(text.length, range.location + range.length)
        let paragraphs = text.paragraphRange(for: NSRange(location: start, length: end - start))
        text.enumerateSubstrings(in: paragraphs, options: [.byParagraphs, .substringNotRequired]) { _, lineRange, enclosing, _ in
            self.styleLine(storage, text: text, lineRange: lineRange, enclosing: enclosing)
        }
    }

    func styleAll(_ storage: NSTextStorage) {
        storage.beginEditing()
        style(storage, in: NSRange(location: 0, length: storage.length))
        storage.endEditing()
    }

    private func styleLine(_ storage: NSTextStorage, text: NSString, lineRange: NSRange, enclosing: NSRange) {
        let line = text.substring(with: lineRange) as NSString
        // An attachment line is a single U+FFFC character.
        if line.length == 1, line.character(at: 0) == 0xFFFC {
            let attachment = storage.attribute(.attachment, at: lineRange.location, effectiveRange: nil)
            storage.setAttributes(bodyAttributes, range: enclosing)
            if let attachment {
                storage.addAttribute(.attachment, value: attachment, range: lineRange)
            }
            storage.addAttribute(.paragraphStyle, value: paragraphStyle(spacingBefore: 8 * scale, alignment: .center), range: enclosing)
            return
        }
        let info = MarkdownLine.classify(line)
        var base = bodyAttributes
        var contentFont = bodyFont
        var contentColor = DS.Palette.ink
        var struck = false
        let markerWidth = width(of: line.substring(to: min(line.length, info.markerRange.location + info.markerRange.length)), font: bodyFont)
        switch info.kind {
        case let .heading(level):
            contentFont = headingFont(level)
            base[.font] = contentFont
            base[.paragraphStyle] = paragraphStyle(spacingBefore: (level == 1 ? 14 : 10) * scale)
        case .bullet, .ordered:
            base[.paragraphStyle] = paragraphStyle(indent: markerWidth)
        case let .checklist(checked):
            base[.paragraphStyle] = paragraphStyle(indent: markerWidth)
            if checked {
                contentColor = DS.Palette.ink3
                struck = true
            }
        case .quote:
            contentFont = Fonts.reading(size: bodySize, italic: true)
            contentColor = DS.Palette.ink2
            base[.font] = contentFont
            base[.paragraphStyle] = paragraphStyle(indent: markerWidth)
        case .rule, .attachment:
            contentColor = DS.Palette.ink3
        case .body:
            break
        }
        base[.foregroundColor] = contentColor
        if struck {
            base[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
            base[.strikethroughColor] = DS.Palette.ink3
        }
        storage.setAttributes(base, range: enclosing)
        // Block markers.
        if info.markerRange.length > 0 {
            let marker = NSRange(location: lineRange.location + info.markerRange.location, length: info.markerRange.length)
            storage.addAttribute(.foregroundColor, value: DS.Palette.ink3, range: marker)
            storage.removeAttribute(.strikethroughStyle, range: marker)
            if case .heading = info.kind {
                storage.addAttribute(.font, value: Fonts.reading(size: contentFont.pointSize), range: marker)
            }
            if let box = info.boxRange {
                let boxRange = NSRange(location: lineRange.location + box.location, length: box.length)
                storage.addAttributes([.foregroundColor: DS.Palette.leafText,
                                       .font: Fonts.ui(size: bodySize * 0.9, weight: .bold),
                                       .cursor: NSCursor.pointingHand], range: boxRange)
            }
        }
        // Inline spans.
        if case .rule = info.kind { return }
        let start = info.markerRange.location + info.markerRange.length
        for span in MarkdownInline.spans(in: line, from: start) {
            let content = NSRange(location: lineRange.location + span.contentRange.location, length: span.contentRange.length)
            switch span.kind {
            case .bold:
                storage.addAttribute(.font, value: Fonts.reading(size: contentFont.pointSize, weight: .bold, italic: info.kind == .quote), range: content)
            case .italic:
                storage.addAttribute(.font, value: Fonts.reading(size: contentFont.pointSize, weight: contentFont == bodyFont ? .regular : .semibold, italic: true), range: content)
            case .boldItalic:
                storage.addAttribute(.font, value: Fonts.reading(size: contentFont.pointSize, weight: .bold, italic: true), range: content)
            case .code:
                storage.addAttributes([.font: Fonts.ui(size: contentFont.pointSize * 0.88, weight: .medium),
                                       .backgroundColor: DS.Palette.well], range: content)
            case .strikethrough:
                storage.addAttributes([.strikethroughStyle: NSUnderlineStyle.single.rawValue,
                                       .strikethroughColor: DS.Palette.ink2], range: content)
            case let .link(url):
                var attributes: [NSAttributedString.Key: Any] = [.foregroundColor: DS.Palette.leafText,
                                                                 .underlineStyle: NSUnderlineStyle.single.rawValue,
                                                                 .underlineColor: DS.Palette.leafText]
                if let link = URL(string: url), link.scheme != nil { attributes[.link] = link }
                storage.addAttributes(attributes, range: content)
            }
            for (n, marker) in span.markerRanges.enumerated() {
                let range = NSRange(location: lineRange.location + marker.location, length: marker.length)
                storage.addAttribute(.foregroundColor, value: DS.Palette.ink3, range: range)
                // A link's "(address)" is set smaller so the words lead.
                if case .link = span.kind, n == 1, marker.length > 3 {
                    storage.addAttribute(.font, value: Fonts.ui(size: (contentFont.pointSize * 0.72).rounded()), range: range)
                }
            }
        }
    }

    private func width(of text: String, font: NSFont) -> CGFloat {
        guard !text.isEmpty else { return 0 }
        return ceil((text as NSString).size(withAttributes: [.font: font]).width)
    }
}

/// Converts between the stored Markdown and the editor's text, where each attachment line is one attachment
/// character carrying the attachment's id and caption.
@MainActor
enum EditorText {
    static func attributed(from markdown: String, entry: Entry, styler: MarkdownStyler) -> NSAttributedString {
        let result = NSMutableAttributedString()
        let infos = Dictionary(entry.attachments.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let lines = markdown.components(separatedBy: "\n")
        for (i, line) in lines.enumerated() {
            if let ref = AttachmentMarkup.parseLine(line) {
                let attachment = EntryAttachment(id: ref.id, caption: ref.caption, info: infos[ref.id])
                result.append(NSAttributedString(attachment: attachment))
            } else {
                result.append(NSAttributedString(string: line, attributes: styler.bodyAttributes))
            }
            if i < lines.count - 1 { result.append(NSAttributedString(string: "\n", attributes: styler.bodyAttributes)) }
        }
        return result
    }

    static func markdown(from text: NSAttributedString) -> String {
        let string = text.string
        guard string.contains("\u{FFFC}") else { return string }
        var output = ""
        let ns = string as NSString
        var cursor = 0
        text.enumerateAttribute(.attachment, in: NSRange(location: 0, length: text.length)) { value, range, _ in
            guard let attachment = value as? EntryAttachment else { return }
            if range.location > cursor { output += ns.substring(with: NSRange(location: cursor, length: range.location - cursor)) }
            output += AttachmentMarkup.markup(id: attachment.attachmentID, caption: attachment.caption)
            cursor = range.location + range.length
        }
        if cursor < ns.length { output += ns.substring(from: cursor) }
        return output
    }
}
