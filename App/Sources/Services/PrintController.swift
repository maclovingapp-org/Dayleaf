import AppKit
import DayleafCore

/// Prints entries, or saves them as PDF, typeset like a notebook: New York, generous margins, the date over each
/// entry, photos at the width of the text with their captions, page numbers at the foot.
@MainActor
enum PrintController {
    static func printEntries(_ entries: [Entry], model: AppModel, asPDF: Bool = false) {
        Task { await run(entries, model: model, asPDF: asPDF) }
    }

    static func printRange(ids: [UUID], model: AppModel, asPDF: Bool) async {
        guard let library = model.library else { return }
        EditorBridge.current?.flush()
        await model.document?.saveNow()
        var entries: [Entry] = []
        for id in ids {
            if let entry = try? await library.loadEntry(id: id) { entries.append(entry) }
        }
        await run(entries, model: model, asPDF: asPDF)
    }

    private static func run(_ entries: [Entry], model: AppModel, asPDF: Bool) async {
        guard let library = model.library, !entries.isEmpty else { return }
        let sorted = entries.sorted { ($0.day, $0.createdAt) < ($1.day, $1.createdAt) }
        var images: [UUID: NSImage] = [:]
        for entry in sorted {
            for info in entry.referencedAttachments where info.kind == .image {
                if let data = try? await library.loadAttachment(id: info.id),
                   let image = AttachmentCache.downsample(data, maxPixel: 1800) {
                    images[info.id] = image
                }
            }
        }
        let info = NSPrintInfo.shared.copy() as! NSPrintInfo
        info.topMargin = 64
        info.bottomMargin = 64
        info.leftMargin = 72
        info.rightMargin = 72
        info.horizontalPagination = .fit
        info.verticalPagination = .automatic
        info.isVerticallyCentered = false
        info.dictionary()[NSPrintInfo.AttributeKey.headerAndFooter] = true
        var url: URL?
        if asPDF {
            let panel = NSSavePanel()
            panel.allowedContentTypes = [.pdf]
            panel.nameFieldStringValue = sorted.count == 1 ? "\(sorted[0].day) \(ExportNaming.safeName(sorted[0].title)).pdf"
                : "Dayleaf \(sorted.first!.day) to \(sorted.last!.day).pdf"
            panel.message = "PDF files are not encrypted."
            guard panel.runModal() == .OK, let chosen = panel.url else { return }
            url = chosen
            info.jobDisposition = .save
            info.dictionary()[NSPrintInfo.AttributeKey.jobSavingURL] = chosen
        }
        let width = info.paperSize.width - info.leftMargin - info.rightMargin
        let text = typeset(sorted, journals: model.contents.journals, images: images, width: width)
        let view = PrintTextView(frame: NSRect(x: 0, y: 0, width: width, height: 100))
        view.textStorage?.setAttributedString(text)
        view.sizeToFit()
        let operation = NSPrintOperation(view: view, printInfo: info)
        operation.showsPrintPanel = !asPDF
        operation.showsProgressPanel = true
        operation.jobTitle = sorted.count == 1 ? sorted[0].title : "Dayleaf"
        if operation.run(), let url {
            model.notice = "Saved \(url.lastPathComponent). This PDF is not encrypted."
        }
    }

    /// Writes entries straight to a PDF file without panels (used by the Debug journey checks).
    @discardableResult
    static func writePDF(_ entries: [Entry], journals: [Journal], images: [UUID: NSImage], to url: URL) -> Bool {
        let info = NSPrintInfo.shared.copy() as! NSPrintInfo
        info.topMargin = 64
        info.bottomMargin = 64
        info.leftMargin = 72
        info.rightMargin = 72
        info.horizontalPagination = .fit
        info.dictionary()[NSPrintInfo.AttributeKey.headerAndFooter] = true
        info.jobDisposition = .save
        info.dictionary()[NSPrintInfo.AttributeKey.jobSavingURL] = url
        let width = info.paperSize.width - info.leftMargin - info.rightMargin
        let sorted = entries.sorted { ($0.day, $0.createdAt) < ($1.day, $1.createdAt) }
        let view = PrintTextView(frame: NSRect(x: 0, y: 0, width: width, height: 100))
        view.textStorage?.setAttributedString(typeset(sorted, journals: journals, images: images, width: width))
        view.sizeToFit()
        let operation = NSPrintOperation(view: view, printInfo: info)
        operation.showsPrintPanel = false
        operation.showsProgressPanel = false
        return operation.run()
    }

    /// Renders entries into a clean, printed form: Markdown markers removed, styles applied.
    static func typeset(_ entries: [Entry], journals: [Journal], images: [UUID: NSImage], width: CGFloat) -> NSAttributedString {
        let out = NSMutableAttributedString()
        let ink = NSColor(hex: 0x26241F)
        let ink2 = NSColor(hex: 0x5A5446)
        let leaf = NSColor(hex: 0x355F30)
        func para(spacing: CGFloat = 6, before: CGFloat = 0, indent: CGFloat = 0, align: NSTextAlignment = .natural) -> NSParagraphStyle {
            let style = NSMutableParagraphStyle()
            style.lineHeightMultiple = 1.35
            style.paragraphSpacing = spacing
            style.paragraphSpacingBefore = before
            style.headIndent = indent
            style.alignment = align
            return style
        }
        let body: [NSAttributedString.Key: Any] = [.font: Fonts.reading(size: 11.5), .foregroundColor: ink, .paragraphStyle: para()]
        let journalNames = Dictionary(uniqueKeysWithValues: journals.map { ($0.id, $0.name) })
        for (n, entry) in entries.enumerated() {
            var meta = DayFormat.page(entry.day) + " · " + DayFormat.time(entry.createdAt)
            if let name = journalNames[entry.journalID] { meta += " · " + name }
            if entry.starred { meta += " · ★" }
            let header = NSMutableAttributedString(string: meta + "\n", attributes: [
                .font: Fonts.reading(size: 10.5, italic: true), .foregroundColor: ink2,
                .paragraphStyle: para(spacing: 10, before: n == 0 ? 0 : 30),
            ])
            out.append(header)
            for line in entry.body.components(separatedBy: "\n") {
                let info = MarkdownLine.classify(line)
                switch info.kind {
                case let .attachment(id, caption):
                    if let image = images[id] {
                        let attachment = NSTextAttachment()
                        let scale = min(1, width / max(1, image.size.width), 360 / max(1, image.size.height))
                        attachment.image = image
                        attachment.bounds = CGRect(x: 0, y: 0, width: image.size.width * scale, height: image.size.height * scale)
                        let pic = NSMutableAttributedString(attachment: attachment)
                        pic.addAttribute(.paragraphStyle, value: para(spacing: 4, before: 6, align: .center), range: NSRange(location: 0, length: pic.length))
                        out.append(pic)
                        out.append(NSAttributedString(string: "\n", attributes: [.paragraphStyle: para(spacing: 2, align: .center)]))
                    }
                    if !caption.isEmpty {
                        out.append(NSAttributedString(string: caption + "\n", attributes: [
                            .font: Fonts.reading(size: 10, italic: true), .foregroundColor: ink2, .paragraphStyle: para(spacing: 10, align: .center),
                        ]))
                    }
                    continue
                case .rule:
                    out.append(NSAttributedString(string: "⁂\n", attributes: [.font: Fonts.reading(size: 11), .foregroundColor: ink2,
                                                                               .paragraphStyle: para(spacing: 10, before: 6, align: .center)]))
                    continue
                default:
                    break
                }
                let ns = line as NSString
                let start = info.markerRange.location + info.markerRange.length
                var attributes = body
                var prefix = ""
                switch info.kind {
                case let .heading(level):
                    attributes[.font] = Fonts.reading(size: level == 1 ? 18 : (level == 2 ? 15 : 13), weight: .semibold)
                    attributes[.paragraphStyle] = para(spacing: 4, before: 8)
                case .bullet:
                    prefix = String(repeating: "    ", count: info.indent / 2) + "•  "
                    attributes[.paragraphStyle] = para(spacing: 3, indent: 16)
                case let .ordered(number):
                    prefix = String(repeating: "    ", count: info.indent / 2) + "\(number).  "
                    attributes[.paragraphStyle] = para(spacing: 3, indent: 18)
                case let .checklist(checked):
                    prefix = checked ? "☑  " : "☐  "
                    attributes[.paragraphStyle] = para(spacing: 3, indent: 18)
                    if checked { attributes[.foregroundColor] = ink2 }
                case .quote:
                    attributes[.font] = Fonts.reading(size: 11.5, italic: true)
                    attributes[.foregroundColor] = ink2
                    let style = para(indent: 18).mutableCopy() as! NSMutableParagraphStyle
                    style.firstLineHeadIndent = 18
                    attributes[.paragraphStyle] = style
                default:
                    break
                }
                let paragraph = NSMutableAttributedString(string: prefix, attributes: attributes)
                var cursor = start
                for span in MarkdownInline.spans(in: ns, from: start) {
                    if span.range.location > cursor {
                        paragraph.append(NSAttributedString(string: MarkdownText.unescape(ns.substring(with: NSRange(location: cursor, length: span.range.location - cursor))), attributes: attributes))
                    }
                    var spanAttributes = attributes
                    let size = (attributes[.font] as? NSFont)?.pointSize ?? 11.5
                    switch span.kind {
                    case .bold: spanAttributes[.font] = Fonts.reading(size: size, weight: .bold)
                    case .italic: spanAttributes[.font] = Fonts.reading(size: size, italic: true)
                    case .boldItalic: spanAttributes[.font] = Fonts.reading(size: size, weight: .bold, italic: true)
                    case .code: spanAttributes[.font] = Fonts.ui(size: size * 0.9)
                    case .strikethrough: spanAttributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
                    case .link: spanAttributes[.foregroundColor] = leaf; spanAttributes[.underlineStyle] = NSUnderlineStyle.single.rawValue
                    }
                    paragraph.append(NSAttributedString(string: ns.substring(with: span.contentRange), attributes: spanAttributes))
                    cursor = span.range.location + span.range.length
                }
                if cursor < ns.length {
                    paragraph.append(NSAttributedString(string: MarkdownText.unescape(ns.substring(from: cursor)), attributes: attributes))
                }
                paragraph.append(NSAttributedString(string: "\n", attributes: attributes))
                out.append(paragraph)
            }
            if !entry.tags.isEmpty {
                out.append(NSAttributedString(string: entry.tags.map { "#\($0)" }.joined(separator: "  ") + "\n", attributes: [
                    .font: Fonts.ui(size: 9), .foregroundColor: ink2, .paragraphStyle: para(spacing: 6, before: 6),
                ]))
            }
        }
        return out
    }
}

/// A text view that adds the page number at the foot of each printed page.
final class PrintTextView: NSTextView {
    override var pageFooter: NSAttributedString {
        let page = NSPrintOperation.current?.currentPage ?? 1
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        return NSAttributedString(string: "\(page)", attributes: [.font: Fonts.reading(size: 9), .foregroundColor: NSColor(hex: 0x5A5446),
                                                                 .paragraphStyle: style])
    }

    override var pageHeader: NSAttributedString { NSAttributedString() }
}
