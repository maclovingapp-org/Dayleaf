import AppKit
import DayleafCore
import SwiftUI
import UniformTypeIdentifiers

/// The editor currently on screen, so menu commands (Insert Photo…, Find) can reach it.
@MainActor
enum EditorBridge {
    static weak var current: EditorView.Coordinator?
}

/// Hosts MarkdownTextView for the open entry.
struct EditorView: NSViewRepresentable {
    let document: EntryDocument
    let library: Library?
    var scale: CGFloat
    var isEditable = true

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSScrollView {
        let textView = MarkdownTextView(usingTextLayoutManager: true)
        textView.isRichText = true
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.usesFindBar = true
        textView.isIncrementalSearchingEnabled = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isContinuousSpellCheckingEnabled = true
        textView.drawsBackground = false
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.lineFragmentPadding = 6
        textView.insertionPointColor = DS.Palette.leaf
        textView.selectedTextAttributes = [.backgroundColor: DS.Palette.leafWash]
        textView.linkTextAttributes = [.foregroundColor: DS.Palette.leafText, .underlineStyle: NSUnderlineStyle.single.rawValue,
                                       .cursor: NSCursor.pointingHand]
        textView.setAccessibilityLabel("Entry text")
        textView.registerForDraggedTypes([.fileURL, .png, .tiff])

        let scroll = NSScrollView()
        scroll.documentView = textView
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        scroll.scrollerStyle = .overlay
        scroll.contentView.drawsBackground = false

        let coordinator = context.coordinator
        coordinator.textView = textView
        coordinator.library = library
        textView.delegate = coordinator
        textView.textStorage?.delegate = coordinator
        textView.onInsertFiles = { [weak coordinator] urls, data, index in coordinator?.insert(urls: urls, data: data, at: index) }
        EditorBridge.current = coordinator
        coordinator.load(document, scale: scale)
        DispatchQueue.main.async {
            textView.window?.makeFirstResponder(textView)
            #if DEBUG
            LaunchProbe.mark("editor-cursor")
            #endif
        }
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        let coordinator = context.coordinator
        coordinator.library = library
        coordinator.textView?.isEditable = isEditable
        EditorBridge.current = coordinator
        if coordinator.document !== document || coordinator.loadedRevision != document.externalRevision || coordinator.scale != scale {
            coordinator.load(document, scale: scale)
        }
    }

    static func dismantleNSView(_ nsView: NSScrollView, coordinator: Coordinator) {
        coordinator.flush()
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate, NSTextStorageDelegate, AttachmentHost {
        weak var textView: MarkdownTextView?
        var library: Library?
        private(set) var document: EntryDocument?
        private(set) var loadedRevision = -1
        private(set) var scale: CGFloat = 1
        private var styler = MarkdownStyler()
        private var isLoading = false
        private var syncTask: Task<Void, Never>?
        private var needsRestyleAfterMarkedText = false

        var availableWidth: CGFloat {
            guard let textView else { return 560 }
            return textView.bounds.width - 2 * textView.textContainerInset.width - 12
        }

        func load(_ document: EntryDocument, scale: CGFloat) {
            flush()
            let sameDocument = self.document === document
            self.document = document
            self.scale = scale
            loadedRevision = document.externalRevision
            styler = MarkdownStyler(scale: scale)
            guard let textView, let storage = textView.textStorage else { return }
            let selection = textView.selectedRange()
            isLoading = true
            let text = EditorText.attributed(from: document.entry.body, entry: document.entry, styler: styler)
            storage.setAttributedString(text)
            storage.enumerateAttribute(.attachment, in: NSRange(location: 0, length: storage.length)) { value, _, _ in
                (value as? EntryAttachment)?.host = self
            }
            styler.styleAll(storage)
            isLoading = false
            textView.typingAttributes = styler.bodyAttributes
            textView.undoManager?.removeAllActions()
            if sameDocument {
                textView.setSelectedRange(NSRange(location: min(selection.location, storage.length), length: 0))
            } else {
                textView.setSelectedRange(NSRange(location: storage.length, length: 0))
                textView.scroll(.zero)
            }
            textView.needsDisplay = true
        }

        /// Pushes pending text to the document now (before switching entries, locking or quitting).
        func flush() {
            guard syncTask != nil else { return }
            syncTask?.cancel()
            syncTask = nil
            sync()
        }

        private func sync() {
            guard let textView, let storage = textView.textStorage, let document else { return }
            document.editorChanged(body: EditorText.markdown(from: storage))
        }

        /// Hands the text to the document at most every 0.2 s while typing (a throttle, not a debounce, so
        /// continuous typing is still saved).
        private func scheduleSync() {
            guard syncTask == nil else { return }
            syncTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(200))
                guard !Task.isCancelled else { return }
                self?.syncTask = nil
                self?.sync()
            }
        }

        // MARK: Restyling as you type

        nonisolated func textStorage(_ textStorage: NSTextStorage, didProcessEditing editedMask: NSTextStorageEditActions,
                                     range editedRange: NSRange, changeInLength delta: Int) {
            nonisolated(unsafe) let textStorage = textStorage
            MainActor.assumeIsolated {
                guard editedMask.contains(.editedCharacters), !isLoading else { return }
                if textView?.hasMarkedText() == true {
                    needsRestyleAfterMarkedText = true
                    return
                }
                styler.style(textStorage, in: editedRange)
            }
        }

        func textDidChange(_ notification: Notification) {
            guard !isLoading, let textView else { return }
            if needsRestyleAfterMarkedText, !textView.hasMarkedText(), let storage = textView.textStorage {
                needsRestyleAfterMarkedText = false
                storage.beginEditing()
                styler.style(storage, in: storage.editedRange.location == NSNotFound
                             ? NSRange(location: 0, length: storage.length)
                             : textView.selectedRange())
                storage.endEditing()
            }
            scheduleSync()
            LockMonitor.shared.noteActivity()
        }

        func textView(_ textView: NSTextView, clickedOnLink link: Any, at charIndex: Int) -> Bool {
            if let url = link as? URL, url.scheme == "http" || url.scheme == "https" || url.scheme == "mailto" {
                NSWorkspace.shared.open(url)
                return true
            }
            return false
        }

        // MARK: Attachments

        func attachmentCaptionChanged() { scheduleSync() }

        func chooseFiles() {
            guard let window = textView?.window else { return }
            let panel = NSOpenPanel()
            panel.allowsMultipleSelection = true
            panel.canChooseDirectories = false
            panel.prompt = "Insert"
            panel.message = "Choose photos or files to add to this entry. Dayleaf keeps an encrypted copy."
            panel.beginSheetModal(for: window) { [weak self] response in
                guard response == .OK else { return }
                let urls = panel.urls
                MainActor.assumeIsolated {
                    guard let self, let textView = self.textView else { return }
                    self.insert(urls: urls, data: [], at: textView.selectedRange().location)
                }
            }
        }

        func insert(urls: [URL], data: [Data], at index: Int) {
            guard let library, let document else { return }
            Task {
                var made: [(EntryAttachment, AttachmentInfo)] = []
                var sources: [(String, Data)] = data.enumerated().map { ("Pasted image \($0.offset + 1).png", $0.element) }
                for url in urls {
                    let accessing = url.startAccessingSecurityScopedResource()
                    defer { if accessing { url.stopAccessingSecurityScopedResource() } }
                    guard let bytes = try? await Task.detached(operation: { try Data(contentsOf: url) }).value else { continue }
                    sources.append((url.lastPathComponent, bytes))
                }
                for (name, bytes) in sources {
                    let type = UTType(filenameExtension: (name as NSString).pathExtension)
                    let size = AttachmentCache.pixelSize(bytes)
                    let isImage = (type?.conforms(to: .image) ?? false) && size != nil
                    let info = AttachmentInfo(filename: name, kind: isImage ? .image : .file, byteCount: bytes.count,
                                              pixelWidth: size?.0, pixelHeight: size?.1)
                    do {
                        try await library.saveAttachment(bytes, id: info.id)
                        let attachment = EntryAttachment(id: info.id, caption: "", info: info)
                        attachment.host = self
                        made.append((attachment, info))
                    } catch {
                        document.entry.attachments = document.entry.attachments // no change
                    }
                }
                guard !made.isEmpty, let textView = self.textView, self.document === document,
                      let storage = textView.textStorage else { return }
                document.entry.attachments.append(contentsOf: made.map(\.1))
                let insertion = NSMutableAttributedString()
                let ns = storage.string as NSString
                let at = min(index, ns.length)
                if at > 0, ns.character(at: at - 1) != 0x0A { insertion.append(NSAttributedString(string: "\n", attributes: styler.bodyAttributes)) }
                for (n, (attachment, _)) in made.enumerated() {
                    insertion.append(NSAttributedString(attachment: attachment))
                    if n < made.count - 1 { insertion.append(NSAttributedString(string: "\n", attributes: styler.bodyAttributes)) }
                }
                insertion.append(NSAttributedString(string: "\n", attributes: styler.bodyAttributes))
                let range = NSRange(location: at, length: 0)
                if textView.shouldChangeText(in: range, replacementString: insertion.string) {
                    storage.replaceCharacters(in: range, with: insertion)
                    styler.style(storage, in: NSRange(location: at, length: insertion.length))
                    textView.didChangeText()
                    textView.setSelectedRange(NSRange(location: at + insertion.length, length: 0))
                }
                self.flush()
                self.sync()
            }
        }

        func openAttachment(_ attachment: EntryAttachment) {
            guard let library else { return }
            Task {
                guard let data = try? await library.loadAttachment(id: attachment.attachmentID),
                      let url = try? TemporaryFiles.write(data, named: attachment.info?.filename ?? "Attachment") else { return }
                NSWorkspace.shared.open(url)
            }
        }

        func saveAttachmentCopy(_ attachment: EntryAttachment) {
            guard let library, let window = textView?.window else { return }
            let panel = NSSavePanel()
            panel.nameFieldStringValue = attachment.info?.filename ?? "Attachment"
            panel.message = "The copy is not encrypted."
            panel.beginSheetModal(for: window) { response in
                guard response == .OK, let url = panel.url else { return }
                Task {
                    if let data = try? await library.loadAttachment(id: attachment.attachmentID) {
                        try? data.write(to: url, options: .atomic)
                    }
                }
            }
        }

        func removeAttachment(_ attachment: EntryAttachment) {
            guard let textView, let storage = textView.textStorage else { return }
            var target: NSRange?
            storage.enumerateAttribute(.attachment, in: NSRange(location: 0, length: storage.length)) { value, range, stop in
                if (value as? EntryAttachment) === attachment { target = range; stop.pointee = true }
            }
            guard var range = target else { return }
            let ns = storage.string as NSString
            if range.location + range.length < ns.length, ns.character(at: range.location + range.length) == 0x0A { range.length += 1 }
            if textView.shouldChangeText(in: range, replacementString: "") {
                storage.replaceCharacters(in: range, with: "")
                textView.didChangeText()
            }
        }
    }
}
