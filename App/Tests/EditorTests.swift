import AppKit
import DayleafCore
import Testing
@testable import Dayleaf

/// The editor, tested in the app process: styling, list continuation, formatting commands, undo,
/// attachments and typing speed in a long entry.
@MainActor
@Suite("Editor")
struct EditorTests {
    func makeEditor(_ markdown: String = "", attachments: [AttachmentInfo] = []) -> (MarkdownTextView, EditorView.Coordinator, EntryDocument) {
        let model = AppModel(settings: AppSettings(defaults: UserDefaults(suiteName: "DayleafTests-\(UUID().uuidString)")!))
        let entry = Entry(journalID: UUID(), day: .today, body: markdown, attachments: attachments)
        let document = EntryDocument(entry: entry, isDraft: false, model: model)
        let coordinator = EditorView.Coordinator()
        let textView = MarkdownTextView(usingTextLayoutManager: true)
        textView.frame = NSRect(x: 0, y: 0, width: 800, height: 600)
        textView.allowsUndo = true
        textView.isRichText = true
        textView.delegate = coordinator
        textView.textStorage?.delegate = coordinator
        coordinator.textView = textView
        coordinator.load(document, scale: 1)
        let window = NSWindow(contentRect: textView.frame, styleMask: [.titled], backing: .buffered, defer: true)
        window.contentView = textView
        return (textView, coordinator, document)
    }

    @Test func usesTextKit2() {
        let (textView, _, _) = makeEditor("Hello")
        #expect(textView.textLayoutManager != nil)
    }

    @Test func stylesHeadingsAndBold() throws {
        let (textView, _, _) = makeEditor("# Title\nSome **bold** words")
        let storage = try #require(textView.textStorage)
        let titleFont = try #require(storage.attribute(.font, at: 3, effectiveRange: nil) as? NSFont)
        let bodyFont = try #require(storage.attribute(.font, at: 10, effectiveRange: nil) as? NSFont)
        #expect(titleFont.pointSize > bodyFont.pointSize)
        let boldIndex = ("# Title\nSome **" as NSString).length
        let boldFont = try #require(storage.attribute(.font, at: boldIndex, effectiveRange: nil) as? NSFont)
        #expect(boldFont.fontDescriptor.symbolicTraits.contains(.bold))
        #expect(storage.string == "# Title\nSome **bold** words")
    }

    @Test func returnContinuesAndEndsLists() {
        let (textView, coordinator, document) = makeEditor("- milk")
        textView.setSelectedRange(NSRange(location: 6, length: 0))
        textView.insertNewline(nil)
        #expect(textView.string == "- milk\n- ")
        textView.insertNewline(nil)
        #expect(textView.string == "- milk\n")
        coordinator.flush()
        #expect(document.entry.body == "- milk\n")
    }

    @Test func formattingCommandsAndUndo() throws {
        let (textView, _, _) = makeEditor("word")
        // Tests have no event loop to close undo groups, so each command gets its own group, as a key press would.
        let undo = try #require(textView.undoManager)
        undo.groupsByEvent = false
        func step(_ action: () -> Void) {
            undo.beginUndoGrouping()
            action()
            undo.endUndoGrouping()
        }
        textView.setSelectedRange(NSRange(location: 0, length: 4))
        step { textView.toggleBoldface(nil) }
        #expect(textView.string == "**word**")
        step { textView.toggleBoldface(nil) }
        #expect(textView.string == "word")
        textView.setSelectedRange(NSRange(location: 0, length: 0))
        step { textView.makeHeading2(nil) }
        #expect(textView.string == "## word")
        step { textView.toggleChecklist(nil) }
        #expect(textView.string == "- [ ] word")
        step { textView.toggleChecklistItem(nil) }
        #expect(textView.string == "- [x] word")
        undo.undo()
        #expect(textView.string == "- [ ] word")
        undo.undo()
        #expect(textView.string == "## word")
    }

    @Test func attachmentsRoundTripThroughTheEditor() {
        let info = AttachmentInfo(filename: "p.jpg", kind: .image, byteCount: 10, pixelWidth: 300, pixelHeight: 200)
        let markdown = "Before\n" + AttachmentMarkup.markup(id: info.id, caption: "A caption") + "\nAfter"
        let (textView, coordinator, document) = makeEditor(markdown, attachments: [info])
        #expect(textView.string == "Before\n\u{FFFC}\nAfter")
        #expect(EditorText.markdown(from: textView.textStorage!) == markdown)
        textView.setSelectedRange(NSRange(location: (textView.string as NSString).length, length: 0))
        textView.insertText(" too", replacementRange: textView.selectedRange())
        coordinator.flush()
        #expect(document.entry.body == markdown + " too")
    }

    @Test func typingStaysFastInALongEntry() {
        // About 20,000 words of mixed Markdown.
        var paragraphs: [String] = []
        let sample = "Walked along the river this morning, and the light on the water was **silver** and *soft*. "
        for i in 0..<1200 {
            switch i % 6 {
            case 0: paragraphs.append("## Part \(i)")
            case 1: paragraphs.append("- [ ] item \(i) " + sample)
            case 2: paragraphs.append("> " + sample)
            default: paragraphs.append(sample + sample)
            }
        }
        let markdown = paragraphs.joined(separator: "\n")
        #expect(MarkdownText.wordCount(of: markdown) > 20_000)
        let clock = ContinuousClock()
        var textView: MarkdownTextView!
        let loadTime = clock.measure { textView = makeEditor(markdown).0 }
        #expect(loadTime < .seconds(1.5), "load: \(loadTime)")
        textView.setSelectedRange(NSRange(location: (textView.string as NSString).length / 2, length: 0))
        var worst: Duration = .zero
        for ch in "The quick brown fox jumps over the lazy dog, again and again." {
            let elapsed = clock.measure {
                textView.insertText(String(ch), replacementRange: textView.selectedRange())
            }
            worst = max(worst, elapsed)
        }
        // A keystroke must fit well inside one frame at 60 Hz.
        #expect(worst < .milliseconds(16), "worst keystroke: \(worst)")
    }
}
