import AppKit
import DayleafCore
import UniformTypeIdentifiers

/// The writing surface: a TextKit 2 text view that keeps Markdown as its text, with list continuation,
/// clickable checklists, formatting commands and dropped photos and files.
final class MarkdownTextView: NSTextView {
    /// Called with dropped or pasted files and image data; the editor stores them and inserts attachments.
    var onInsertFiles: (([URL], [Data], Int) -> Void)?
    var placeholder = "Write about your day"
    var maxColumnWidth: CGFloat = DS.Size.pageWidth
    var verticalInset: CGFloat = 28

    override var acceptsFirstResponder: Bool { true }

    // MARK: Layout: a centred column with generous margins.

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        let horizontal = max(DS.Space.xl, (newSize.width - maxColumnWidth) / 2)
        if abs(textContainerInset.width - horizontal) > 0.5 {
            textContainerInset = NSSize(width: horizontal, height: verticalInset)
        }
    }

    override func didChangeText() {
        super.didChangeText()
        // The placeholder is drawn only while empty; redraw fully when crossing that edge.
        if (string as NSString).length <= 1 { needsDisplay = true }
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        if string.isEmpty, !hasMarkedText() {
            let attributes: [NSAttributedString.Key: Any] = [
                .font: (typingAttributes[.font] as? NSFont) ?? Fonts.reading(size: 17),
                .foregroundColor: DS.Palette.ink3,
            ]
            let origin = NSPoint(x: textContainerInset.width + (textContainer?.lineFragmentPadding ?? 5),
                                 y: textContainerInset.height + 4)
            (placeholder as NSString).draw(at: origin, withAttributes: attributes)
        }
    }

    // MARK: Editing helpers (registered with undo)

    func replace(_ range: NSRange, with text: String, select: NSRange? = nil) {
        guard shouldChangeText(in: range, replacementString: text) else { return }
        textStorage?.replaceCharacters(in: range, with: text)
        didChangeText()
        if let select { setSelectedRange(select) }
    }

    private var nsString: NSString { string as NSString }

    private func currentLineRange() -> NSRange {
        nsString.lineRange(for: NSRange(location: selectedRange().location, length: 0))
    }

    private func lineContentRange(_ lineRange: NSRange) -> NSRange {
        var range = lineRange
        if range.length > 0, nsString.character(at: range.location + range.length - 1) == 0x0A { range.length -= 1 }
        return range
    }

    // MARK: Return continues lists

    override func insertNewline(_ sender: Any?) {
        guard !hasMarkedText() else { return super.insertNewline(sender) }
        let selection = selectedRange()
        let lineRange = lineContentRange(currentLineRange())
        // Only when the caret is at the end of the line.
        guard selection.length == 0, selection.location == lineRange.location + lineRange.length else {
            return super.insertNewline(sender)
        }
        let line = nsString.substring(with: lineRange)
        switch MarkdownLine.continuation(after: line) {
        case .none:
            super.insertNewline(sender)
        case .endList:
            // Return on an empty item ends the list.
            replace(lineRange, with: "", select: NSRange(location: lineRange.location, length: 0))
        case let .continueWith(prefix):
            insertText("\n" + prefix, replacementRange: selection)
        }
    }

    // MARK: Clicking a checklist box toggles it

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let index = characterIndexForInsertion(at: point)
        if event.clickCount == 1, toggleCheckbox(near: index, point: point) { return }
        super.mouseDown(with: event)
    }

    private func toggleCheckbox(near index: Int, point: NSPoint) -> Bool {
        guard index <= nsString.length, nsString.length > 0 else { return false }
        let lineRange = lineContentRange(nsString.lineRange(for: NSRange(location: min(index, nsString.length - 1), length: 0)))
        let info = MarkdownLine.classify(nsString.substring(with: lineRange))
        guard let box = info.boxRange else { return false }
        let boxRange = NSRange(location: lineRange.location + box.location, length: box.length)
        guard index >= boxRange.location - 1, index <= boxRange.location + boxRange.length else { return false }
        toggleCheckbox(inLine: lineRange)
        return true
    }

    @discardableResult
    private func toggleCheckbox(inLine lineRange: NSRange) -> Bool {
        let info = MarkdownLine.classify(nsString.substring(with: lineRange))
        guard case let .checklist(checked) = info.kind, let box = info.boxRange else { return false }
        let mark = NSRange(location: lineRange.location + box.location + 1, length: 1)
        let selection = selectedRange()
        replace(mark, with: checked ? " " : "x", select: selection)
        return true
    }

    @objc func toggleChecklistItem(_ sender: Any?) {
        let lineRange = lineContentRange(currentLineRange())
        if !toggleCheckbox(inLine: lineRange) { setLinePrefix("- [ ] ") }
    }

    // MARK: Inline formatting

    @objc func toggleBoldface(_ sender: Any?) { wrapSelection(with: "**") }
    @objc func toggleItalics(_ sender: Any?) { wrapSelection(with: "*") }
    @objc func toggleStrikethrough(_ sender: Any?) { wrapSelection(with: "~~") }

    // AppKit's Font menu actions route here too.
    override func changeFont(_ sender: Any?) {}

    private func wrapSelection(with marker: String) {
        let range = selectedRange()
        let m = (marker as NSString).length
        let selected = nsString.substring(with: range)
        // Unwrap when the selection is already wrapped (inside or outside the markers).
        if selected.hasPrefix(marker), selected.hasSuffix(marker), (selected as NSString).length >= 2 * m {
            let inner = (selected as NSString).substring(with: NSRange(location: m, length: (selected as NSString).length - 2 * m))
            replace(range, with: inner, select: NSRange(location: range.location, length: (inner as NSString).length))
            return
        }
        if range.location >= m, range.location + range.length + m <= nsString.length,
           nsString.substring(with: NSRange(location: range.location - m, length: m)) == marker,
           nsString.substring(with: NSRange(location: range.location + range.length, length: m)) == marker {
            let outer = NSRange(location: range.location - m, length: range.length + 2 * m)
            replace(outer, with: selected, select: NSRange(location: outer.location, length: range.length))
            return
        }
        replace(range, with: marker + selected + marker, select: NSRange(location: range.location + m, length: range.length))
    }

    @objc func insertMarkdownLink(_ sender: Any?) {
        let range = selectedRange()
        let selected = nsString.substring(with: range)
        if selected.hasPrefix("http://") || selected.hasPrefix("https://") {
            replace(range, with: "[](\(selected))", select: NSRange(location: range.location + 1, length: 0))
        } else {
            let text = "[\(selected)](https://)"
            let urlStart = range.location + (selected as NSString).length + 3
            replace(range, with: text, select: NSRange(location: urlStart, length: 8))
        }
    }

    // MARK: Block formatting

    @objc func makeHeading1(_ sender: Any?) { setLinePrefix("# ") }
    @objc func makeHeading2(_ sender: Any?) { setLinePrefix("## ") }
    @objc func makeHeading3(_ sender: Any?) { setLinePrefix("### ") }
    @objc func makeBodyText(_ sender: Any?) { setLinePrefix("") }
    @objc func toggleBulletedList(_ sender: Any?) { setLinePrefix("- ", toggle: true) }
    @objc func toggleNumberedList(_ sender: Any?) { setLinePrefix("1. ", toggle: true) }
    @objc func toggleChecklist(_ sender: Any?) { setLinePrefix("- [ ] ", toggle: true) }
    @objc func toggleQuote(_ sender: Any?) { setLinePrefix("> ", toggle: true) }

    /// Replaces the block marker of every selected line. With `toggle`, lines that already have this kind of
    /// marker lose it instead. Numbered lists count up.
    private func setLinePrefix(_ prefix: String, toggle: Bool = false) {
        let selection = selectedRange()
        let block = nsString.lineRange(for: selection)
        var lines: [String] = []
        nsString.substring(with: block).enumerateLines { line, _ in lines.append(line) }
        if lines.isEmpty { lines = [""] }
        let infos = lines.map { MarkdownLine.classify($0) }
        func sameKind(_ kind: LineKind) -> Bool {
            switch (kind, prefix) {
            case (.bullet, "- "), (.ordered, "1. "), (.checklist, "- [ ] "), (.quote, "> "): return true
            case let (.heading(level), p): return p == String(repeating: "#", count: level) + " "
            default: return false
            }
        }
        let removing = toggle && infos.allSatisfy { sameKind($0.kind) }
        var number = 1
        let rewritten = zip(lines, infos).map { line, info -> String in
            if case .attachment = info.kind { return line }
            let ns = line as NSString
            let body = ns.substring(from: min(ns.length, info.markerRange.location + info.markerRange.length))
            let indent = String(repeating: " ", count: info.indent)
            if removing || prefix.isEmpty { return indent + body }
            if prefix == "1. " {
                defer { number += 1 }
                return indent + "\(number). " + body
            }
            return indent + prefix + body
        }
        var replacement = rewritten.joined(separator: "\n")
        if nsString.substring(with: block).hasSuffix("\n") { replacement += "\n" }
        let newLength = (replacement as NSString).length
        let caret = selection.length == 0 && lines.count == 1
            ? NSRange(location: block.location + (rewritten[0] as NSString).length, length: 0)
            : NSRange(location: block.location, length: max(0, newLength - (replacement.hasSuffix("\n") ? 1 : 0)))
        replace(block, with: replacement, select: caret)
    }

    // MARK: Drops and pastes of photos and files

    override var readablePasteboardTypes: [NSPasteboard.PasteboardType] {
        super.readablePasteboardTypes + [.fileURL, .png, .tiff]
    }

    override func readSelection(from pboard: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        if insertFiles(from: pboard, at: selectedRange().location) { return true }
        return super.readSelection(from: pboard, type: type)
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        let point = convert(sender.draggingLocation, from: nil)
        let index = characterIndexForInsertion(at: point)
        if sender.draggingSource as? NSTextView !== self, insertFiles(from: sender.draggingPasteboard, at: index) {
            return true
        }
        return super.performDragOperation(sender)
    }

    private func insertFiles(from pboard: NSPasteboard, at index: Int) -> Bool {
        let urls = (pboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
        if !urls.isEmpty {
            onInsertFiles?(urls, [], index)
            return true
        }
        // Image data without a file (a copied screenshot), but only when there's no text to paste.
        if pboard.string(forType: .string) == nil {
            for type in [NSPasteboard.PasteboardType.png, .tiff] {
                if let data = pboard.data(forType: type) {
                    onInsertFiles?([], [data], index)
                    return true
                }
            }
        }
        return false
    }

    override func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
        switch item.action {
        case #selector(toggleBoldface(_:)), #selector(toggleItalics(_:)), #selector(toggleStrikethrough(_:)),
             #selector(insertMarkdownLink(_:)), #selector(makeHeading1(_:)), #selector(makeHeading2(_:)),
             #selector(makeHeading3(_:)), #selector(makeBodyText(_:)), #selector(toggleBulletedList(_:)),
             #selector(toggleNumberedList(_:)), #selector(toggleChecklist(_:)), #selector(toggleQuote(_:)),
             #selector(toggleChecklistItem(_:)):
            return isEditable
        default:
            return super.validateUserInterfaceItem(item)
        }
    }
}
