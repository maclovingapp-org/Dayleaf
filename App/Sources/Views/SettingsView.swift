import DayleafCore
import MaclovingOnboarding
import SwiftUI

/// Settings: a persistent category sidebar with search under the traffic lights, and grouped native controls
/// under a compact page title.
struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var tab: Tab = .general
    @State private var query = ""
    @FocusState private var searchFocused: Bool

    enum Tab: String, CaseIterable, Identifiable {
        case general = "General", security = "Privacy & Lock", writing = "Templates", reminders = "Reminder", data = "Import & Export"
        var id: String { rawValue }
        var glyph: GlyphName {
            switch self {
            case .general: .gear
            case .security: .lock
            case .writing: .journal
            case .reminders: .bell
            case .data: .export
            }
        }

        /// Words a search should find this page by: its settings and controls.
        var keywords: String {
            switch self {
            case .general: "quick entry shortcut keyboard menu bar text size bigger smaller default journal welcome onboarding"
            case .security: "lock sleep screen idle after minutes touch id fingerprint passphrase password recovery key privacy encryption"
            case .writing: "templates prompts writing starting points"
            case .reminders: "reminder notification daily evening time remind"
            case .data: "import export day one markdown json pdf backup print journal folder recently deleted"
            }
        }

        func matches(_ text: String) -> Bool {
            let haystack = (rawValue + " " + keywords).lowercased()
            return text.lowercased().split(separator: " ").allSatisfy { haystack.contains($0) }
        }
    }

    private var visibleTabs: [Tab] { Tab.allCases.filter { $0.matches(query) } }

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Search", text: $query)
                        .textFieldStyle(.plain)
                        .focused($searchFocused)
                        .accessibilityLabel("Search settings")
                        .onSubmit { if let first = visibleTabs.first { tab = first } }
                    if !query.isEmpty {
                        Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary) }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Clear search")
                    }
                }
                .font(.body)
                .padding(.horizontal, 8)
                .frame(height: 28)
                .background(Color(nsColor: .quaternaryLabelColor).opacity(0.5), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .padding(.horizontal, 12)
                .padding(.top, DS.Size.trafficLights)
                .padding(.bottom, 10)

                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(visibleTabs) { item in
                            Button {
                                tab = item
                            } label: {
                                SidebarRowLabel(title: item.rawValue, glyph: item.glyph, isSelected: tab == item)
                            }
                            .buttonStyle(RowButtonStyle(isSelected: tab == item))
                            .accessibilityAddTraits(tab == item ? .isSelected : [])
                        }
                        if visibleTabs.isEmpty {
                            Text("No settings match “\(query)”.")
                                .font(.subheadline)
                                .foregroundStyle(Color.ink2)
                                .padding(.horizontal, 8)
                                .padding(.top, 4)
                        }
                    }
                    .padding(.horizontal, 12)
                }
                .scrollIndicators(.never)
            }
            .frame(width: 200)
            .background(WindowMaterial().ignoresSafeArea())

            ScrollView {
                VStack(alignment: .leading, spacing: DS.Space.l) {
                    Text(tab.rawValue).font(.title3.weight(.semibold)).foregroundStyle(Color.ink)
                        .accessibilityAddTraits(.isHeader)
                    switch tab {
                    case .general: GeneralSettings()
                    case .security: SecuritySettings()
                    case .writing: WritingSettings()
                    case .reminders: ReminderSettings()
                    case .data: DataSettings()
                    }
                }
                .padding(.horizontal, DS.Space.xl)
                .padding(.top, 20)
                .padding(.bottom, DS.Space.xl)
                .frame(maxWidth: 560, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Color.paper)
        }
        .frame(width: 720, height: 520)
        .ignoresSafeArea()
        .background(SettingsWindowChrome())
        .environment(\.textScale, min(1.2, model.settings.textScale))
        .onChange(of: query) {
            if let first = visibleTabs.first, !visibleTabs.contains(tab) { tab = first }
        }
    }
}

/// Gives the Settings window a full-size content area under transparent title-bar chrome, so the category
/// sidebar runs to the top behind the real traffic lights.
private struct SettingsWindowChrome: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { ChromeView() }
    func updateNSView(_ view: NSView, context: Context) {}

    private final class ChromeView: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window else { return }
            window.styleMask.insert(.fullSizeContentView)
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.toolbar = nil
        }
    }
}

/// A titled group of settings: a section label, the rows in one rounded card sized to its content, and an
/// optional note under it.
struct SettingsGroup<Content: View>: View {
    let title: String
    var note: String?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color.ink2)
                .padding(.leading, 2)
                .accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 10) {
                content
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.page, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.rule.opacity(0.6)))
            if let note {
                Text(note).font(.subheadline).foregroundStyle(Color.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 2)
            }
        }
    }
}

private struct GeneralSettings: View {
    @Environment(AppModel.self) private var model
    @State private var recording = false
    @State private var shortcutTaken = false

    var body: some View {
        @Bindable var settings = model.settings
        VStack(alignment: .leading, spacing: DS.Space.xl) {
            SettingsGroup(title: "Quick entry", note: shortcutTaken ? "Another app already uses that shortcut. Try a different one." :
                            "Press the shortcut anywhere to write a few lines without opening the main window.") {
                HStack {
                    Text("Shortcut").type(.ui).foregroundStyle(Color.ink)
                    Spacer()
                    ShortcutRecorder(recording: $recording) { shortcut in
                        let previous = model.settings.quickEntryShortcut
                        model.settings.quickEntryShortcut = shortcut
                        if !QuickEntryController.shared.registerShortcut() {
                            shortcutTaken = true
                            model.settings.quickEntryShortcut = previous
                            QuickEntryController.shared.registerShortcut()
                        } else {
                            shortcutTaken = false
                        }
                    }
                }
                Toggle("Show Dayleaf in the menu bar", isOn: $settings.showMenuBarItem)
                    .toggleStyle(LeafSwitchStyle())
            }
            SettingsGroup(title: "Text size", note: "Changes the size of entries and of Dayleaf’s own text. View › Make Text Bigger does the same.") {
                HStack(spacing: DS.Space.m) {
                    Button("Smaller") { model.settings.adjustText(by: -0.1) }
                        .buttonStyle(.bordered)
                        .disabled(model.settings.textScale <= 0.85)
                    Text("\(Int((model.settings.textScale * 100).rounded())) %").type(.uiStrong).foregroundStyle(Color.ink).monospacedDigit()
                        .frame(minWidth: 50)
                        .accessibilityLabel("Text size \(Int((model.settings.textScale * 100).rounded())) percent")
                    Button("Bigger") { model.settings.adjustText(by: 0.1) }
                        .buttonStyle(.bordered)
                        .disabled(model.settings.textScale >= 1.6)
                }
            }
            if model.isOpen {
                SettingsGroup(title: "Default journal", note: "New entries go here unless you’re looking at another journal.") {
                    Segmented(options: model.contents.journals.prefix(4).map { ($0.id, $0.name) },
                              selection: Binding(get: { model.contents.defaultJournal?.id ?? UUID() },
                                                 set: { model.contents.defaultJournalID = $0; model.saveContents() }))
                }
            }
            SettingsGroup(title: "Welcome") {
                Button("Show the Welcome Window") { Onboarding.show(model: model) }
                    .buttonStyle(.bordered)
            }
        }
    }
}

/// Records a global shortcut: click, then press the keys.
struct ShortcutRecorder: View {
    @Environment(AppModel.self) private var model
    @Binding var recording: Bool
    /// Large key caps, for onboarding.
    var large = false
    let onRecord: (Shortcut) -> Void
    @State private var monitor: Any?

    var body: some View {
        Button {
            recording ? stop() : start()
        } label: {
            if recording {
                Text("Press keys…").type(large ? .title : .ui).foregroundStyle(Color.leafText)
                    .frame(minWidth: large ? 230 : 110, minHeight: large ? 48 : 26)
            } else {
                KeyCaps(keys: model.settings.quickEntryShortcut.symbols, large: large)
                    .frame(minWidth: large ? 230 : 110, minHeight: large ? 48 : 26)
            }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, large ? DS.Space.s : DS.Space.xs)
        .padding(.vertical, large ? DS.Space.s : 0)
        .background(Color.well, in: RoundedRectangle(cornerRadius: DS.Radius.control, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.control, style: .continuous).strokeBorder(Color.leaf, lineWidth: 2).opacity(recording ? 1 : 0))
        .accessibilityLabel("Quick entry shortcut, \(model.settings.quickEntryShortcut.display)")
        .accessibilityHint("Press to record a new shortcut")
        .accessibilityValue(recording ? "Recording. Press the new shortcut, or Escape to cancel." : "")
        .onDisappear(perform: stop)
    }

    private func start() {
        recording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 { // Escape cancels.
                MainActor.assumeIsolated { stop() }
                return nil
            }
            if let shortcut = HotKey.shortcut(from: event) {
                MainActor.assumeIsolated {
                    onRecord(shortcut)
                    stop()
                }
                return nil
            }
            return nil
        }
    }

    private func stop() {
        recording = false
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}

private struct SecuritySettings: View {
    @Environment(AppModel.self) private var model
    @State private var changing = false
    @State private var newRecovery: String?
    @State private var touchIDError: String?
    @State private var confirmRegenerate = false

    var body: some View {
        @Bindable var settings = model.settings
        VStack(alignment: .leading, spacing: DS.Space.xl) {
            SettingsGroup(title: "Lock", note: "Locking clears the journal from memory. Your quick-entry shortcut still works while locked.") {
                Toggle("Lock when the Mac sleeps or the screen locks", isOn: $settings.lockOnSleep)
                    .toggleStyle(LeafSwitchStyle())
                HStack {
                    Text("Lock after").type(.ui).foregroundStyle(Color.ink)
                    Spacer()
                    Segmented(options: [(5, "5 min"), (15, "15 min"), (60, "1 hour"), (0, "Never")],
                              selection: Binding(get: { model.settings.lockAfterMinutes },
                                                 set: { model.settings.lockAfterMinutes = $0; LockMonitor.shared.rescheduleIdleLock() }))
                }
                Button("Lock Now") { Task { await model.lock() } }
                    .buttonStyle(.bordered)
                    .disabled(!model.isOpen)
            }
            SettingsGroup(title: "Touch ID", note: touchIDError ?? BiometricUnlock.unavailableReason
                          ?? (model.isOpen ? nil : "Unlock Dayleaf to change this.")) {
                Toggle("Unlock with Touch ID", isOn: Binding(get: { model.settings.useTouchID }, set: setTouchID))
                    .toggleStyle(LeafSwitchStyle())
                    .disabled(!model.isOpen || (!BiometricUnlock.isAvailable && !model.settings.useTouchID))
            }
            SettingsGroup(title: "Passphrase and recovery key",
                          note: "A new recovery key replaces the old one, which stops working.") {
                HStack(spacing: DS.Space.s) {
                    Button("Change Passphrase…") { changing = true }
                        .buttonStyle(.bordered)
                    Button("Make a New Recovery Key…") { confirmRegenerate = true }
                        .buttonStyle(.bordered)
                }
                .disabled(!model.isOpen)
            }
            SettingsGroup(title: "Privacy") {
                Text("Dayleaf never connects to the internet with your journal. Entries, photos and the search index are encrypted on this Mac with AES-256, using a key made from your passphrase. Update checks are the only network use.")
                    .type(.ui).foregroundStyle(Color.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .sheet(isPresented: $changing) { ChangePassphraseSheet() }
        .sheet(item: Binding(get: { newRecovery.map { RecoveryWrapper(key: $0) } }, set: { newRecovery = $0?.key })) { item in
            SheetCard(title: "Your new recovery key", width: 480) {
                Text("Store it somewhere safe. Your old recovery key no longer works.").type(.ui).foregroundStyle(Color.ink2)
                RecoveryKeyBox(key: item.key)
                HStack(spacing: DS.Space.s) {
                    Button("Copy") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(item.key, forType: .string)
                    }
                    .buttonStyle(.bordered)
                    Button("Save as File…") { RecoveryKeyActions.save(item.key) }
                        .buttonStyle(.bordered)
                    Button("Print…") { RecoveryKeyActions.print(item.key) }
                        .buttonStyle(.bordered)
                    Spacer()
                    Button("Done") { newRecovery = nil }
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut(.defaultAction)
                }
            }
        }
        .alert("Make a new recovery key?", isPresented: $confirmRegenerate) {
            Button("Make New Key") {
                Task { newRecovery = try? await model.library?.regenerateRecoveryKey() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Your current recovery key will stop working.")
        }
    }

    private func setTouchID(_ on: Bool) {
        touchIDError = nil
        if on {
            Task {
                guard let library = model.library else { return }
                do {
                    try BiometricUnlock.store(try await library.masterKeyData())
                    model.settings.useTouchID = true
                } catch {
                    touchIDError = "Touch ID couldn’t be turned on."
                }
            }
        } else {
            BiometricUnlock.remove()
            model.settings.useTouchID = false
        }
    }
}

struct RecoveryWrapper: Identifiable {
    let key: String
    var id: String { key }
}

private struct ChangePassphraseSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var current = ""
    @State private var new = ""
    @State private var confirm = ""
    @State private var error: String?
    @State private var working = false
    @FocusState private var focus: Int?

    var body: some View {
        SheetCard(title: "Change passphrase", width: 420) {
            SecureField("Current passphrase", text: $current, prompt: Text("Current passphrase").foregroundStyle(Color.ink3)).focused($focus, equals: 0).fieldChrome(focused: focus == 0)
            SecureField("New passphrase, at least 8 characters", text: $new, prompt: Text("New passphrase, at least 8 characters").foregroundStyle(Color.ink3)).focused($focus, equals: 1).fieldChrome(focused: focus == 1)
            SecureField("New passphrase again", text: $confirm, prompt: Text("New passphrase again").foregroundStyle(Color.ink3)).focused($focus, equals: 2).fieldChrome(focused: focus == 2)
                .onSubmit(save)
            if let error { NoticeLine(text: error, tone: .error) }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .buttonStyle(.bordered)
                    .keyboardShortcut(.cancelAction)
                Button(working ? "Changing…" : "Change Passphrase", action: save)
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(working || current.isEmpty || new.count < 8 || new != confirm)
            }
        }
        .onAppear { focus = 0 }
    }

    private func save() {
        guard let library = model.library, new.count >= 8, new == confirm else { return }
        working = true
        Task {
            if await library.verify(passphrase: current) {
                do {
                    try await library.changePassphrase(to: new)
                    model.notice = "Passphrase changed. Your recovery key still works."
                    dismiss()
                } catch {
                    self.error = "The passphrase couldn’t be changed."
                }
            } else {
                self.error = "The current passphrase isn’t right."
            }
            working = false
        }
    }
}

private struct WritingSettings: View {
    @Environment(AppModel.self) private var model
    @State private var selected: UUID?
    @State private var newPrompt = ""
    @FocusState private var focus: String?

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.xl) {
            if !model.isOpen {
                Text("Unlock Dayleaf to edit templates and prompts. They’re stored encrypted with your journal.")
                    .type(.ui).foregroundStyle(Color.ink2)
            } else {
                SettingsGroup(title: "Templates", note: "Offered on an empty page. Write them in Markdown.") {
                    HStack(alignment: .top, spacing: DS.Space.m) {
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(model.contents.templates) { template in
                                Button {
                                    selected = template.id
                                } label: {
                                    Text(template.name).type(.ui).foregroundStyle(Color.ink).lineLimit(1)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .padding(.horizontal, DS.Space.s).frame(height: DS.Size.row)
                                }
                                .buttonStyle(RowButtonStyle(isSelected: selected == template.id))
                                .accessibilityAddTraits(selected == template.id ? .isSelected : [])
                            }
                            HStack {
                                Button {
                                    let template = EntryTemplate(name: "New template", body: "## \n")
                                    model.contents.templates.append(template)
                                    model.saveContents()
                                    selected = template.id
                                } label: { Glyph(.plus, size: 14) }
                                    .buttonStyle(IconButtonStyle())
                                    .accessibilityLabel("Add template")
                                Button {
                                    model.contents.templates.removeAll { $0.id == selected }
                                    model.saveContents()
                                    selected = model.contents.templates.first?.id
                                } label: { Glyph(.trash, size: 14) }
                                    .buttonStyle(IconButtonStyle())
                                    .disabled(selected == nil)
                                    .accessibilityLabel("Delete template")
                            }
                        }
                        .frame(width: 170)
                        if let index = model.contents.templates.firstIndex(where: { $0.id == selected }) {
                            VStack(alignment: .leading, spacing: DS.Space.s) {
                                TextField("Name", text: binding(index, \.name), prompt: Text("Name").foregroundStyle(Color.ink3))
                                    .focused($focus, equals: "name")
                                    .fieldChrome(focused: focus == "name")
                                TextEditor(text: binding(index, \.body))
                                    .font(Font(Fonts.reading(size: 14)))
                                    .scrollContentBackground(.hidden)
                                    .focused($focus, equals: "body")
                                    .padding(DS.Space.s)
                                    .frame(height: 170)
                                    .background(Color.well, in: RoundedRectangle(cornerRadius: DS.Radius.control))
                                    .overlay(RoundedRectangle(cornerRadius: DS.Radius.control).strokeBorder(focus == "body" ? Color.leaf : Color.controlEdge, lineWidth: focus == "body" ? 2 : 1))
                                    .accessibilityLabel("Template text")
                            }
                        } else {
                            Text("Choose a template to edit it.").type(.ui).foregroundStyle(Color.ink2)
                        }
                    }
                }
                SettingsGroup(title: "Prompts", note: "One is offered each day on an empty page.") {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(model.contents.prompts.enumerated()), id: \.offset) { index, prompt in
                            HStack {
                                Text(prompt).type(.readingSmall).foregroundStyle(Color.ink)
                                Spacer()
                                Button {
                                    model.contents.prompts.remove(at: index)
                                    model.saveContents()
                                } label: { Glyph(.close, size: 11) }
                                    .buttonStyle(IconButtonStyle(size: 22))
                                    .accessibilityLabel("Remove prompt")
                            }
                            .padding(.vertical, DS.Space.xs)
                            Hairline()
                        }
                        HStack {
                            TextField("Add a prompt", text: $newPrompt, prompt: Text("Add a prompt").foregroundStyle(Color.ink3))
                                .focused($focus, equals: "prompt")
                                .fieldChrome(focused: focus == "prompt")
                                .onSubmit(addPrompt)
                            Button("Add", action: addPrompt)
                                .buttonStyle(.bordered)
                                .disabled(newPrompt.trimmingCharacters(in: .whitespaces).isEmpty)
                        }
                        .padding(.top, DS.Space.s)
                    }
                }
            }
        }
        .onAppear { selected = selected ?? model.contents.templates.first?.id }
    }

    private func addPrompt() {
        let prompt = newPrompt.trimmingCharacters(in: .whitespaces)
        guard !prompt.isEmpty else { return }
        model.contents.prompts.append(prompt)
        model.saveContents()
        newPrompt = ""
    }

    private func binding(_ index: Int, _ keyPath: WritableKeyPath<EntryTemplate, String>) -> Binding<String> {
        Binding(get: { index < model.contents.templates.count ? model.contents.templates[index][keyPath: keyPath] : "" },
                set: { value in
                    guard index < model.contents.templates.count else { return }
                    model.contents.templates[index][keyPath: keyPath] = value
                    model.saveContents()
                })
    }
}

private struct ReminderSettings: View {
    @Environment(AppModel.self) private var model
    @State private var status: Reminders.Status = .notAsked

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.xl) {
            SettingsGroup(title: "Daily reminder",
                          note: "A quiet notification at the time you choose. Dayleaf asks for permission to send notifications only when you turn this on.") {
                Toggle("Remind me to write", isOn: Binding(get: { model.settings.reminderEnabled }, set: setEnabled))
                    .toggleStyle(LeafSwitchStyle())
                HStack {
                    Text("Time").type(.ui).foregroundStyle(Color.ink)
                    Spacer()
                    Menu {
                        ForEach(Array(stride(from: 6 * 60, through: 23 * 60 + 30, by: 30)), id: \.self) { minutes in
                            Button(timeLabel(minutes)) {
                                model.settings.reminderMinutes = minutes
                                if model.settings.reminderEnabled { Task { _ = await Reminders.enable(minutes: minutes) } }
                            }
                        }
                    } label: {
                        Chip(text: timeLabel(model.settings.reminderMinutes))
                    }
                    .menuStyle(.button)
                    .buttonStyle(.plain)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .accessibilityLabel("Reminder time, \(timeLabel(model.settings.reminderMinutes))")
                }
                .disabled(!model.settings.reminderEnabled)
                HStack(spacing: DS.Space.s) {
                    Circle().fill(status == .allowed ? Color.leaf : (status == .denied ? Color.danger : Color.controlEdge))
                        .frame(width: 8, height: 8)
                    Text(statusText).type(.small).foregroundStyle(Color.ink2)
                    if status == .denied {
                        Button("Open System Settings") { Reminders.openSystemSettings() }
                            .buttonStyle(.borderless)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
        .task {
            status = await Reminders.status()
            for await _ in NotificationCenter.default.notifications(named: NSApplication.didBecomeActiveNotification) {
                status = await Reminders.status()
            }
        }
    }

    private var statusText: String {
        switch status {
        case .allowed: "Notifications are allowed."
        case .denied: "Notifications are turned off for Dayleaf in System Settings."
        case .notAsked: "Dayleaf hasn’t asked to send notifications."
        }
    }

    private func timeLabel(_ minutes: Int) -> String {
        let date = Calendar.current.date(from: DateComponents(hour: minutes / 60, minute: minutes % 60)) ?? Date()
        return date.formatted(date: .omitted, time: .shortened)
    }

    private func setEnabled(_ on: Bool) {
        if on {
            Task {
                let ok = await Reminders.enable(minutes: model.settings.reminderMinutes)
                model.settings.reminderEnabled = ok
                status = await Reminders.status()
            }
        } else {
            Reminders.disable()
            model.settings.reminderEnabled = false
        }
    }
}

private struct DataSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.xl) {
            SettingsGroup(title: "Export", note: "Exports are not encrypted. If a journal is chosen in the sidebar, only that journal is exported.") {
                HStack(spacing: DS.Space.s) {
                    Button("Markdown Folder…") { ImportExportController.export(.markdown, model: model) }
                    Button("JSON…") { ImportExportController.export(.json, model: model) }
                    Button("PDF…") { model.showingPrintRange = true; PrintRangeMode.asPDF = true }
                }
                .buttonStyle(.bordered)
                .disabled(!model.isOpen)
            }
            SettingsGroup(title: "Import", note: "Entries already in Dayleaf are skipped, so importing twice adds nothing.") {
                HStack(spacing: DS.Space.s) {
                    Button("Day One Export…") { ImportExportController.importFiles(.dayOne, model: model) }
                    Button("Markdown or Text Folder…") { ImportExportController.importFiles(.folder, model: model) }
                }
                .buttonStyle(.bordered)
                .disabled(!model.isOpen)
            }
            SettingsGroup(title: "Journal folder", note: "One encrypted file per entry and per photo. Back it up with Time Machine like any folder.") {
                HStack(spacing: DS.Space.s) {
                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([model.libraryRoot]) }
                    Button("Recently Deleted…") { model.showingRecentlyDeleted = true }
                        .disabled(!model.isOpen)
                }
                .buttonStyle(.bordered)
            }
        }
    }
}

/// Whether the date range sheet exports a PDF instead of printing.
@MainActor
enum PrintRangeMode {
    static var asPDF = false
}
