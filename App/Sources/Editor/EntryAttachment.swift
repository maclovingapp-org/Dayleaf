import AppKit
import DayleafCore
import SwiftUI

/// What an attachment card needs from the editor around it.
@MainActor
protocol AttachmentHost: AnyObject {
    var library: Library? { get }
    var availableWidth: CGFloat { get }
    func attachmentCaptionChanged()
    func openAttachment(_ attachment: EntryAttachment)
    func saveAttachmentCopy(_ attachment: EntryAttachment)
    func removeAttachment(_ attachment: EntryAttachment)
}

/// A photo or file inside the editor's text: one attachment character, shown as a card with its caption.
final class EntryAttachment: NSTextAttachment {
    let attachmentID: UUID
    var caption: String
    var info: AttachmentInfo?
    @MainActor weak var host: AttachmentHost?

    init(id: UUID, caption: String, info: AttachmentInfo?) {
        attachmentID = id
        self.caption = caption
        self.info = info
        super.init(data: nil, ofType: nil)
        allowsTextAttachmentView = true
        // The card view draws everything; an empty image keeps AppKit's placeholder from showing beneath it.
        image = NSImage(size: NSSize(width: 1, height: 1))
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    var isImage: Bool { info?.kind != .file }

    @MainActor
    func displaySize(maxWidth: CGFloat) -> CGSize {
        let captionHeight: CGFloat = 34
        guard isImage else { return CGSize(width: min(maxWidth, 420), height: 56) }
        let width = min(maxWidth, 560)
        var height = width * 2 / 3
        if let w = info?.pixelWidth, let h = info?.pixelHeight, w > 0, h > 0 {
            height = min(440, width * CGFloat(h) / CGFloat(w))
        }
        let imageWidth = info?.pixelWidth.flatMap { w in info?.pixelHeight.map { h in min(width, height * CGFloat(w) / CGFloat(max(h, 1))) } } ?? width
        return CGSize(width: max(imageWidth, 200), height: height + captionHeight)
    }

    override func viewProvider(for parentView: NSView?, location: any NSTextLocation, textContainer: NSTextContainer?) -> NSTextAttachmentViewProvider? {
        let provider = AttachmentViewProvider(textAttachment: self, parentView: parentView, textLayoutManager: textContainer?.textLayoutManager, location: location)
        provider.tracksTextAttachmentViewBounds = true
        return provider
    }
}

final class AttachmentViewProvider: NSTextAttachmentViewProvider {
    override func loadView() {
        nonisolated(unsafe) let provider = self
        MainActor.assumeIsolated {
            guard let attachment = provider.textAttachment as? EntryAttachment else { return }
            let hosting = NSHostingView(rootView: AttachmentCard(attachment: attachment))
            let size = attachment.displaySize(maxWidth: attachment.host?.availableWidth ?? 560)
            hosting.frame = CGRect(origin: .zero, size: size)
            provider.view = hosting
        }
    }

    override func attachmentBounds(for attributes: [NSAttributedString.Key: Any], location: any NSTextLocation,
                                   textContainer: NSTextContainer?, proposedLineFragment: CGRect, position: CGPoint) -> CGRect {
        nonisolated(unsafe) let provider = self
        return MainActor.assumeIsolated {
            guard let attachment = provider.textAttachment as? EntryAttachment else { return .zero }
            let width = proposedLineFragment.width - 8
            let size = attachment.displaySize(maxWidth: max(160, width))
            return CGRect(x: 0, y: -6, width: size.width, height: size.height)
        }
    }
}

/// The card: the photo (decrypted and downsampled on demand) or a file row, and an editable caption.
struct AttachmentCard: View {
    let attachment: EntryAttachment
    @State private var image: NSImage?
    @State private var caption: String
    @State private var failed = false
    @State private var editingCaption = false
    @State private var hovering = false

    init(attachment: EntryAttachment) {
        self.attachment = attachment
        _caption = State(initialValue: attachment.caption)
    }

    var body: some View {
        VStack(spacing: DS.Space.xs) {
            Group {
                if attachment.isImage {
                    ZStack {
                        RoundedRectangle(cornerRadius: DS.Radius.chip).fill(Color.well)
                        if let image {
                            Image(nsImage: image).resizable().aspectRatio(contentMode: .fit)
                                .clipShape(RoundedRectangle(cornerRadius: DS.Radius.chip))
                        } else if failed {
                            VStack(spacing: DS.Space.xs) {
                                Glyph(.warning, color: .ink2)
                                Text("This photo couldn’t be read").type(.small).foregroundStyle(Color.ink2)
                            }
                        }
                    }
                    .accessibilityElement()
                    .accessibilityLabel(caption.isEmpty ? "Photo" : "Photo: \(caption)")
                    .accessibilityAddTraits(.isImage)
                } else {
                    HStack(spacing: DS.Space.m) {
                        Glyph(.paperclip, size: 20, color: .ink2)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(attachment.info?.filename ?? "File").type(.uiStrong).foregroundStyle(Color.ink).lineLimit(1)
                            Text(ByteCountFormatter.string(fromByteCount: Int64(attachment.info?.byteCount ?? 0), countStyle: .file))
                                .type(.small).foregroundStyle(Color.ink2)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, DS.Space.m)
                    .frame(maxHeight: .infinity)
                    .background(Color.well, in: RoundedRectangle(cornerRadius: DS.Radius.control))
                    .overlay(RoundedRectangle(cornerRadius: DS.Radius.control).strokeBorder(Color.rule))
                    .accessibilityElement(children: .combine)
                }
            }
            .onTapGesture(count: 2) { attachment.host?.openAttachment(attachment) }
            .accessibilityAction(named: "Open") { attachment.host?.openAttachment(attachment) }
            .accessibilityAction(named: "Save a Copy") { attachment.host?.saveAttachmentCopy(attachment) }
            .contextMenu {
                Button("Open") { attachment.host?.openAttachment(attachment) }
                Button("Save a Copy…") { attachment.host?.saveAttachmentCopy(attachment) }
                Divider()
                Button("Remove from Entry") { attachment.host?.removeAttachment(attachment) }
            }
            if attachment.isImage {
                Button {
                    editingCaption = true
                } label: {
                    Text(caption.isEmpty ? "Add a caption" : caption)
                        .font(Font(Fonts.reading(size: 14, italic: true)))
                        .foregroundStyle(caption.isEmpty ? Color.ink3 : Color.ink2)
                        .lineLimit(1)
                        .opacity(caption.isEmpty && !hovering ? 0 : 1)
                        .frame(maxWidth: .infinity)
                        .frame(height: 26)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(caption.isEmpty ? "Add a caption" : "Caption, \(caption)")
                .popover(isPresented: $editingCaption, arrowEdge: .bottom) {
                    CaptionEditor(caption: $caption) { editingCaption = false }
                }
                .onChange(of: caption) { _, value in
                    attachment.caption = value
                    attachment.host?.attachmentCaptionChanged()
                }
            }
        }
        .onHover { hovering = $0 }
        .task(id: attachment.attachmentID) {
            guard attachment.isImage, image == nil, let library = attachment.host?.library else { return }
            image = await AttachmentCache.shared.load(attachment.attachmentID, maxPixel: 1400, from: library)
            failed = image == nil
        }
    }
}

/// A small popover for a photo's caption.
private struct CaptionEditor: View {
    @Binding var caption: String
    let done: () -> Void
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: DS.Space.s) {
            TextField("Caption", text: $text, prompt: Text("Caption").foregroundStyle(Color.ink3))
                .focused($focused)
                .fieldChrome(focused: focused)
                .frame(width: 260)
                .onSubmit(save)
            Button("Done", action: save)
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
        }
        .padding(DS.Space.m)
        .background(Color.page)
        .onAppear {
            text = caption
            focused = true
        }
    }

    private func save() {
        caption = text.trimmingCharacters(in: .whitespacesAndNewlines)
        done()
    }
}
