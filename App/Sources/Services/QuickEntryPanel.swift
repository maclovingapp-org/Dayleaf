import AppKit
import DayleafCore
import SwiftUI

/// A small floating panel for a few lines, opened by the global shortcut or the menu bar, without the main window.
/// It never shows earlier entries; while locked, what you write is sealed until you unlock.
@MainActor
final class QuickEntryController: NSObject, NSWindowDelegate {
    static let shared = QuickEntryController()
    private var panel: QuickPanel?
    private weak var model: AppModel?
    private var hotKey: HotKey?
    let state = QuickEntryState()

    func configure(model: AppModel) {
        self.model = model
        registerShortcut()
    }

    /// Registers the global shortcut. Returns false if another app already uses it.
    @discardableResult
    func registerShortcut() -> Bool {
        hotKey?.unregister()
        guard let model else { return false }
        hotKey = HotKey(model.settings.quickEntryShortcut) { QuickEntryController.shared.toggle() }
        return hotKey != nil
    }

    var shortcutIsRegistered: Bool { hotKey != nil }

    func toggle() {
        if let panel, panel.isVisible { close() } else { show() }
    }

    func show() {
        guard let model else { return }
        if panel == nil {
            let panel = QuickPanel(contentRect: NSRect(x: 0, y: 0, width: 520, height: 280),
                                   styleMask: [.titled, .closable, .fullSizeContentView, .nonactivatingPanel, .resizable],
                                   backing: .buffered, defer: false)
            panel.titleVisibility = .hidden
            panel.titlebarAppearsTransparent = true
            panel.isFloatingPanel = true
            panel.level = .floating
            panel.hidesOnDeactivate = false
            panel.becomesKeyOnlyIfNeeded = false
            panel.isMovableByWindowBackground = true
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            panel.minSize = NSSize(width: 380, height: 200)
            panel.delegate = self
            panel.setFrameAutosaveName("QuickEntryPanel")
            panel.title = "Quick Entry"
            panel.contentView = NSHostingView(rootView: QuickEntryView(state: state, model: model, close: { [weak self] in self?.close() })
                .environment(\.textScale, model.settings.textScale))
            if !panel.setFrameUsingName("QuickEntryPanel") {
                if let screen = NSScreen.main {
                    let frame = screen.visibleFrame
                    panel.setFrameOrigin(NSPoint(x: frame.midX - 260, y: frame.maxY - frame.height / 3 - 140))
                }
            }
            self.panel = panel
        }
        state.journalID = state.journalID ?? (model.isOpen ? model.defaultJournalID : nil)
        state.message = nil
        state.focusToken += 1
        panel?.makeKeyAndOrderFront(nil)
        // A non-activating panel shown from another app: make its text view first responder explicitly so typing
        // lands here without bringing Dayleaf's main window forward.
        DispatchQueue.main.async { [weak self] in
            guard let panel = self?.panel, let view = panel.contentView, let text = Self.textView(in: view) else { return }
            panel.makeKey()
            panel.makeFirstResponder(text)
        }
    }

    func close() {
        panel?.orderOut(nil)
    }

    private static func textView(in view: NSView) -> NSTextView? {
        if let text = view as? NSTextView, text.isEditable { return text }
        for sub in view.subviews { if let found = textView(in: sub) { return found } }
        return nil
    }

    /// Called on lock: nothing of the journal may stay visible in the panel.
    func journalLocked() {
        state.journalID = nil
        state.message = nil
    }
}

final class QuickPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { orderOut(nil) }
}

@MainActor
@Observable
final class QuickEntryState {
    var text = ""
    var journalID: UUID?
    var message: String?
    var focusToken = 0
    var saving = false
}

struct QuickEntryView: View {
    @Bindable var state: QuickEntryState
    let model: AppModel
    let close: () -> Void
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.m) {
            HStack(spacing: DS.Space.s) {
                Glyph(.leaf, size: 15, color: .leafText)
                Text("Today, \(DayFormat.monthDay(.today))").type(.uiStrong).foregroundStyle(Color.ink)
                Spacer()
                if model.isOpen {
                    Menu {
                        ForEach(model.contents.journals) { journal in
                            Button(journal.name) { state.journalID = journal.id }
                        }
                    } label: {
                        let journal = model.journal(state.journalID) ?? model.contents.defaultJournal
                        HStack(spacing: DS.Space.xs) {
                            Circle().fill(Color.journal(journal?.color ?? .leaf)).frame(width: 8, height: 8)
                            Text(journal?.name ?? "Journal").type(.small).foregroundStyle(Color.ink)
                            Glyph(.chevronDown, size: 10)
                        }
                        .padding(.horizontal, DS.Space.s)
                        .frame(height: 24)
                        .background(Color.well, in: Capsule(style: .circular))
                    }
                    .menuStyle(.button)
                    .buttonStyle(.plain)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .accessibilityLabel("Journal")
                    .accessibilityValue((model.journal(state.journalID) ?? model.contents.defaultJournal)?.name ?? "")
                } else {
                    HStack(spacing: DS.Space.xs) {
                        Glyph(.lock, size: 13, color: .ink2)
                        Text("Locked").type(.small).foregroundStyle(Color.ink2)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .padding(.top, DS.Space.s)
            TextEditor(text: $state.text)
                .font(Font(Fonts.reading(size: (16 * model.settings.textScale).rounded())))
                .foregroundStyle(Color.ink)
                .scrollContentBackground(.hidden)
                .focused($focused)
                .padding(DS.Space.s)
                .background(Color.well, in: RoundedRectangle(cornerRadius: DS.Radius.card))
                .overlay(RoundedRectangle(cornerRadius: DS.Radius.card).strokeBorder(focused ? Color.leaf : Color.controlEdge, lineWidth: focused ? 2 : 1))
                .accessibilityLabel("Quick entry")
            HStack(spacing: DS.Space.m) {
                Text(state.message ?? (model.isOpen ? "Saved as a new entry today." : "Sealed now, added to your journal when you unlock."))
                    .type(.small).foregroundStyle(Color.ink2).lineLimit(2)
                Spacer()
                Button("Close") { close() }
                    .buttonStyle(.bordered)
                    .keyboardShortcut(.cancelAction)
                Button("Save") { save() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(state.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || state.saving)
            }
        }
        .padding(.horizontal, DS.Space.l)
        .padding(.bottom, DS.Space.l)
        .padding(.top, DS.Space.l)
        .background(Color.page)
        .tint(.leaf)
        .onChange(of: state.focusToken, initial: true) { focused = true }
    }

    private func save() {
        let text = state.text
        state.saving = true
        Task {
            let ok = await model.saveQuickNote(text, journal: state.journalID)
            state.saving = false
            if ok {
                state.text = ""
                state.message = model.isOpen ? "Saved." : "Sealed. It joins your journal when you unlock."
                try? await Task.sleep(for: .milliseconds(700))
                close()
            } else {
                state.message = "Couldn’t save. Your text is still here."
            }
        }
    }
}
