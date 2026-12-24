import AppKit
import DayleafCore
import Foundation
import Observation
import os

/// The places in the sidebar.
enum Place: String, CaseIterable, Identifiable {
    case today, timeline, calendar, year, starred, onThisDay, search

    var id: String { rawValue }

    var title: String {
        switch self {
        case .today: "Today"
        case .timeline: "Timeline"
        case .calendar: "Calendar"
        case .year: "Year"
        case .starred: "Starred"
        case .onThisDay: "On This Day"
        case .search: "Search"
        }
    }

    var glyph: GlyphName {
        switch self {
        case .today: .sun
        case .timeline: .timeline
        case .calendar: .calendar
        case .year: .branch
        case .starred: .star
        case .onThisDay: .onThisDay
        case .search: .search
        }
    }
}

/// A long-running job (import, export, printing) with measured progress and a Cancel button.
@MainActor
@Observable
final class JobState {
    let title: String
    var fraction: Double = 0
    var task: Task<Void, Never>?
    init(title: String) { self.title = title }
}

let log = Logger(subsystem: "com.macloving.dayleaf", category: "app")

/// The app's state: the library, what's open, what's selected. All journal content lives here only while the
/// journal is unlocked; locking clears it.
@MainActor
@Observable
final class AppModel {
    enum Phase: Equatable {
        case starting
        case setup
        case locked
        case unlocking
        case open
        case failed(String)
    }

    let settings: AppSettings
    private(set) var phase: Phase = .starting
    private(set) var library: Library?
    let libraryRoot: URL
    let isFixtureMode: Bool

    var contents = LibraryContents(journals: [], templates: [], prompts: [], defaultJournalID: nil)
    private(set) var items: [UUID: IndexedEntry] = [:]
    /// Every entry, newest first.
    private(set) var summaries: [EntrySummary] = []
    private(set) var searchIndex: SearchIndex?
    private var searchIndexStale = true
    private var indexSaveTask: Task<Void, Never>?

    var place: Place = .today
    var journalFilter: UUID?
    var selectedEntryID: UUID?
    var selectedDay: DayKey = .today
    var visibleMonth: DayKey = DayKey(year: DayKey.today.year, month: DayKey.today.month, day: 1)
    var shownYear: Int = DayKey.today.year
    var query = SearchQuery()
    private(set) var searchResults: [EntrySummary] = []
    private var searchTask: Task<Void, Never>?

    private(set) var document: EntryDocument?
    var damaged: [DamagedItem] = []
    var notice: String?
    /// Bumped by Go › Search (⌘F) to put the cursor in the top bar's search field.
    var searchFocusRequest = 0
    var unlockError: String?
    var job: JobState?
    /// Shown once after setup: the recovery key the person must store.
    var pendingRecoveryKey: String?
    var showingVersionHistory = false
    var showingPrintRange = false
    var showingRecentlyDeleted = false
    var showingDeleteConfirmation = false
    var showingRecoverySheet = false

    init(settings: AppSettings, root: URL? = nil, fixtureMode: Bool = false) {
        self.settings = settings
        isFixtureMode = fixtureMode
        libraryRoot = root ?? AppModel.defaultLibraryRoot()
    }

    static func defaultLibraryRoot() -> URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return support.appendingPathComponent("Dayleaf/Library", isDirectory: true)
    }

    // MARK: Starting, setup, locking

    func start() async {
        // Copies opened in other apps stay behind when Dayleaf doesn't quit normally.
        TemporaryFiles.clear()
        if isFixtureMode {
            await startFixtures()
            return
        }
        guard Library.exists(at: libraryRoot) else {
            phase = .setup
            return
        }
        do {
            library = try Library.open(at: libraryRoot)
            phase = .locked
        } catch VaultError.newerFormat {
            phase = .failed("This journal was made by a newer version of Dayleaf. Update Dayleaf to open it. Nothing has been changed.")
        } catch {
            phase = .failed("Dayleaf could not read its journal folder. Nothing has been changed.")
        }
    }

    private func startFixtures() async {
        let fm = FileManager.default
        try? fm.removeItem(at: libraryRoot)
        let count = Int(ProcessInfo.processInfo.environment["DAYLEAF_FIXTURE_COUNT"] ?? "") ?? 160
        do {
            let (library, recovery) = try await Fixtures.makeLibrary(at: libraryRoot, entryCount: count) { n in
                FixturePhotos.jpeg(number: n)
            }
            self.library = library
            _ = recovery
            if ProcessInfo.processInfo.arguments.contains("-DayleafLocked") {
                await library.lock()
                phase = .locked
            } else {
                await didUnlock()
            }
        } catch {
            phase = .failed("Fixture library could not be made: \(error)")
        }
    }

    /// Creates the journal with the person's passphrase. Returns the recovery key to show once.
    func createLibrary(passphrase: String) async throws -> String {
        let root = libraryRoot
        let (library, recovery) = try await Task.detached { try Library.create(at: root, passphrase: passphrase) }.value
        self.library = library
        return recovery
    }

    /// Finishes setup after the person has stored the recovery key.
    func finishSetup() async {
        pendingRecoveryKey = nil
        await didUnlock()
    }

    func unlock(passphrase: String) async {
        guard let library else { return }
        phase = .unlocking
        unlockError = nil
        do {
            try await library.unlock(passphrase: passphrase)
            await didUnlock()
        } catch {
            unlockError = "That passphrase doesn’t open this journal."
            phase = .locked
        }
    }

    func unlock(recoveryKey: String, newPassphrase: String) async -> Bool {
        guard let library else { return false }
        do {
            try await library.resetPassphrase(recoveryKey: recoveryKey, newPassphrase: newPassphrase)
            // The stored Touch ID key is still the same master key, so Touch ID keeps working.
            await didUnlock()
            return true
        } catch VaultError.passphraseTooShort {
            unlockError = "Use at least 8 characters for the new passphrase."
        } catch {
            unlockError = "That recovery key doesn’t open this journal."
        }
        return false
    }

    func unlockWithTouchID() async {
        guard let library, settings.useTouchID else { return }
        unlockError = nil
        do {
            let key = try await BiometricUnlock.load(reason: "unlock your journal")
            phase = .unlocking
            try await library.unlock(masterKey: key)
            await didUnlock()
        } catch BiometricUnlock.Failure.cancelled {
            phase = .locked
        } catch {
            unlockError = "Touch ID didn’t unlock the journal. Use your passphrase."
            phase = .locked
        }
    }

    private func didUnlock() async {
        guard let library else { return }
        do {
            contents = try await library.loadContents()
        } catch {
            phase = .failed("Dayleaf could not read this journal’s settings file. It has not been changed.")
            return
        }
        if contents.journals.isEmpty {
            contents = .starter()
            try? await library.saveContents(contents)
        }
        if let index = await library.loadIndex() {
            applyIndex(index.entries)
        }
        phase = .open
        selectedDay = .today
        showToday()
        LockMonitor.shared.noteActivity()
        Task { await refreshInBackground() }
    }

    /// Brings the index up to date, adds quick notes written while locked and clears old deleted entries.
    private func refreshInBackground() async {
        guard let library else { return }
        let current = IndexFile(version: IndexFile.currentVersion, entries: Array(items.values))
        do {
            let (index, changed, damaged) = try await library.refreshIndex(current)
            guard phase == .open else { return }
            if changed {
                applyIndex(Self.merged(index.entries, with: items, since: current.entries))
                await saveIndexNow()
            }
            if !damaged.isEmpty {
                self.damaged = damaged
            }
            let notes = try await library.pendingInbox()
            var added = 0
            for note in notes {
                // Already an entry (Dayleaf stopped before it could remove the note): don't replace it.
                if items[note.id] != nil {
                    await library.removeInbox(note.id)
                    continue
                }
                let entry = Entry(id: note.id, journalID: note.journalID.flatMap { id in contents.journals.contains { $0.id == id } ? id : nil }
                                  ?? defaultJournalID,
                                  day: note.day, createdAt: note.createdAt, modifiedAt: note.createdAt, body: note.text)
                // The note is removed only once it is an entry; otherwise it waits for the next unlock.
                guard await persist(entry) else { break }
                await library.removeInbox(note.id)
                added += 1
            }
            if added > 0 {
                notice = added == 1 ? "Added the quick note you wrote while Dayleaf was locked."
                    : "Added \(added) quick notes you wrote while Dayleaf was locked."
                if place == .today { showToday() }
            }
            try? await library.purgeDeleted()
        } catch {
            log.error("Index refresh failed")
        }
    }

    func lock() async {
        guard phase == .open, let library else { return }
        EditorBridge.current?.flush()
        // If this fails, the library keeps the encrypted entry in memory and writes it after the next unlock.
        await document?.saveNow()
        await saveIndexNow()
        await library.lock()
        document = nil
        items = [:]
        summaries = []
        searchIndex = nil
        searchResults = []
        contents = LibraryContents(journals: [], templates: [], prompts: [], defaultJournalID: nil)
        selectedEntryID = nil
        query = SearchQuery()
        damaged = []
        notice = nil
        showingVersionHistory = false
        showingRecentlyDeleted = false
        showingPrintRange = false
        AttachmentCache.shared.clear()
        TemporaryFiles.clear()
        phase = .locked
        if settings.useTouchID && !isFixtureMode { Task { await unlockWithTouchID() } }
        QuickEntryController.shared.journalLocked()
    }

    var isOpen: Bool { phase == .open }

    // MARK: Index

    private func applyIndex(_ entries: [IndexedEntry]) {
        var map: [UUID: IndexedEntry] = [:]
        map.reserveCapacity(entries.count)
        for item in entries { map[item.summary.id] = item }
        items = map
        summaries = entries.map(\.summary).sorted(by: EntrySummary.newestFirst)
        searchIndexStale = true
        refreshSearch()
    }

    func replaceIndex(_ entries: [IndexedEntry]) { applyIndex(entries) }

    /// A refreshed index, with the entries saved or deleted here while the files were being read.
    static func merged(_ refreshed: [IndexedEntry], with live: [UUID: IndexedEntry], since start: [IndexedEntry]) -> [IndexedEntry] {
        var result = Dictionary(refreshed.map { ($0.summary.id, $0) }, uniquingKeysWith: { first, _ in first })
        let before = Dictionary(start.map { ($0.summary.id, $0) }, uniquingKeysWith: { first, _ in first })
        for (id, item) in live where item != before[id] { result[id] = item }
        for id in before.keys where live[id] == nil { result[id] = nil }
        return Array(result.values)
    }

    private func apply(_ item: IndexedEntry) {
        items[item.summary.id] = item
        if let i = summaries.firstIndex(where: { $0.id == item.summary.id }) {
            summaries.remove(at: i)
        }
        let insertAt = summaries.firstIndex { EntrySummary.newestFirst(item.summary, $0) } ?? summaries.endIndex
        summaries.insert(item.summary, at: insertAt)
        searchIndexStale = true
        scheduleIndexSave()
        if place == .search { refreshSearch() }
    }

    private func remove(_ id: UUID) {
        items[id] = nil
        summaries.removeAll { $0.id == id }
        searchIndexStale = true
        scheduleIndexSave()
        if place == .search { refreshSearch() }
    }

    private func scheduleIndexSave() {
        indexSaveTask?.cancel()
        indexSaveTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            await self?.saveIndexNow()
        }
    }

    /// Saves the open entry and the index before quitting, waiting at most a few seconds. The library actor
    /// runs off the main thread, so waiting here can't deadlock. Returns false when text could not be written.
    func saveBeforeQuit() -> Bool {
        guard let library else { return true }
        guard phase == .open else {
            // An entry that could not be written before locking gets a last try.
            let written = Outcome()
            let semaphore = DispatchSemaphore(value: 0)
            Task.detached {
                written.value = await library.writeUnwritten()
                semaphore.signal()
            }
            return semaphore.wait(timeout: .now() + 4) == .success && written.value
        }
        let entry = document?.unsavedEntry
        var indexEntries = Array(items.values)
        let semaphore = DispatchSemaphore(value: 0)
        let pending = entry
        let written = Outcome()
        Task.detached {
            if let pending {
                try? await library.save(pending)
                let item = await library.indexed(pending)
                indexEntries.removeAll { $0.summary.id == item.summary.id }
                indexEntries.append(item)
            }
            written.value = await library.writeUnwritten()
            try? await library.saveIndex(IndexFile(version: IndexFile.currentVersion, entries: indexEntries))
            semaphore.signal()
        }
        return semaphore.wait(timeout: .now() + 4) == .success && written.value
    }

    /// Set by the saving task before it signals, read after.
    private final class Outcome: @unchecked Sendable { var value = false }

    func saveIndexNow() async {
        indexSaveTask?.cancel()
        guard let library, phase == .open else { return }
        let file = IndexFile(version: IndexFile.currentVersion, entries: Array(items.values))
        try? await library.saveIndex(file)
    }

    func summary(_ id: UUID) -> EntrySummary? { items[id]?.summary }

    func journal(_ id: UUID?) -> Journal? {
        guard let id else { return nil }
        return contents.journals.first { $0.id == id }
    }

    var defaultJournalID: UUID {
        contents.defaultJournal?.id ?? contents.journals.first?.id ?? UUID()
    }

    /// Summaries in the chosen journal (or all).
    var filteredSummaries: [EntrySummary] {
        guard let journalFilter else { return summaries }
        return summaries.filter { $0.journalID == journalFilter }
    }

    func entries(on day: DayKey) -> [EntrySummary] {
        filteredSummaries.filter { $0.day == day }.sorted { $0.createdAt < $1.createdAt }
    }

    var writtenDays: Set<DayKey> { Set(filteredSummaries.map(\.day)) }

    // MARK: Search

    func refreshSearch() {
        searchTask?.cancel()
        let query = query
        searchTask = Task { [weak self] in
            guard let self else { return }
            try? await Task.sleep(for: .milliseconds(90))
            guard !Task.isCancelled else { return }
            if self.searchIndexStale || self.searchIndex == nil {
                let snapshot = Array(self.items.values)
                let built = await Task.detached(priority: .userInitiated) { SearchIndex(snapshot) }.value
                guard !Task.isCancelled else { return }
                self.searchIndex = built
                self.searchIndexStale = false
            }
            guard let index = self.searchIndex else { return }
            var effective = query
            if let filter = self.journalFilter, effective.journalIDs.isEmpty { effective.journalIDs = [filter] }
            let results = await Task.detached(priority: .userInitiated) { index.search(effective) }.value
            guard !Task.isCancelled else { return }
            self.searchResults = results
        }
    }

    var tagCounts: [(tag: String, count: Int)] {
        var counts: [String: (String, Int)] = [:]
        for s in summaries {
            for tag in s.tags {
                let key = tag.lowercased()
                counts[key] = (counts[key]?.0 ?? tag, (counts[key]?.1 ?? 0) + 1)
            }
        }
        return counts.values.map { (tag: $0.0, count: $0.1) }.sorted { $0.count > $1.count }
    }

    // MARK: Navigation

    func go(to place: Place) {
        self.place = place
        switch place {
        case .today: showToday()
        case .search: refreshSearch()
        case .calendar:
            show(day: selectedDay)
        default: break
        }
    }

    /// Today: open the most recent entry written today, or a fresh page.
    func showToday() {
        selectedDay = .today
        if let latest = entries(on: .today).last {
            open(latest.id)
        } else {
            newDraft(on: .today)
        }
    }

    func show(day: DayKey) {
        selectedDay = day
        visibleMonth = DayKey(year: day.year, month: day.month, day: 1)
        if place != .calendar { place = .calendar }
        if let first = entries(on: day).first {
            open(first.id)
        } else {
            newDraft(on: day)
        }
    }

    func moveDay(by offset: Int) {
        show(day: selectedDay.adding(days: offset))
    }

    /// The entries the middle column lists for the current place.
    var listedSummaries: [EntrySummary] {
        switch place {
        case .today: entries(on: .today)
        case .calendar: entries(on: selectedDay)
        case .timeline: filteredSummaries
        case .starred: filteredSummaries.filter(\.starred)
        case .onThisDay: WritingDays.onThisDay(.today, in: filteredSummaries).flatMap(\.entries)
        case .search: searchResults
        case .year: []
        }
    }

    func selectAdjacentEntry(_ offset: Int) {
        let list = listedSummaries
        guard !list.isEmpty else { return }
        let index = list.firstIndex { $0.id == selectedEntryID } ?? (offset > 0 ? -1 : list.count)
        let next = min(max(0, index + offset), list.count - 1)
        open(list[next].id)
    }

    // MARK: Entries

    func open(_ id: UUID) {
        guard let library, id != document?.entry.id || document?.isDraft == true else {
            selectedEntryID = id
            return
        }
        EditorBridge.current?.flush()
        let previous = document
        selectedEntryID = id
        Task {
            await previous?.saveNow()
            do {
                let entry = try await library.loadEntry(id: id)
                guard self.selectedEntryID == id else { return }
                // Keys typed while the entry was being read belong to the one still on screen.
                EditorBridge.current?.flush()
                self.document = EntryDocument(entry: entry, isDraft: false, model: self)
            } catch VaultError.newerFormat {
                self.notice = "This entry was saved by a newer version of Dayleaf, so it is shown read-only elsewhere and left unchanged."
            } catch {
                self.notice = "This entry could not be opened."
            }
        }
    }

    /// An empty page that becomes an entry when the person writes something.
    func newDraft(on day: DayKey, journal: UUID? = nil, body: String = "") {
        EditorBridge.current?.flush()
        let previous = document
        Task { await previous?.saveNow() }
        let journalID = journal ?? journalFilter ?? defaultJournalID
        let now = Date()
        let created = day == .today ? now
            : Calendar.journal.date(bySettingHour: Calendar.journal.component(.hour, from: now),
                                    minute: Calendar.journal.component(.minute, from: now), second: 0, of: day.date()) ?? day.date()
        let entry = Entry(journalID: journalID, day: day, createdAt: created, modifiedAt: created, body: body)
        document = EntryDocument(entry: entry, isDraft: true, model: self)
        selectedEntryID = nil
        if !body.isEmpty { document?.scheduleSave() }
    }

    func newEntry(journal: UUID? = nil) {
        let day = place == .calendar ? selectedDay : .today
        if place != .calendar && place != .today { place = .today }
        newDraft(on: day, journal: journal)
    }

    /// Saves an entry and updates the lists. Called by EntryDocument's autosave. Returns whether it was written.
    @discardableResult
    func persist(_ entry: Entry) async -> Bool {
        guard let library, phase == .open else { return false }
        do {
            try await library.save(entry)
            let item = await library.indexed(entry)
            // Locked while saving: the entry is on disk, and nothing readable is kept.
            if phase == .open { apply(item) }
            return true
        } catch {
            notice = "Dayleaf couldn’t save this entry. Your text is still open here."
            log.error("Save failed")
            return false
        }
    }

    func deleteCurrentEntry() async {
        guard let document, let library else { return }
        let id = document.entry.id
        EditorBridge.current?.flush()
        if document.isDraft {
            document.cancelSave()
            newDraft(on: document.entry.day)
            return
        }
        // The last words typed go to Recently Deleted too.
        await document.saveNow()
        document.cancelSave()
        do {
            try await library.delete(entryID: id)
            remove(id)
            let day = document.entry.day
            self.document = nil
            notice = "Moved to Recently Deleted. It stays there for 30 days."
            if let next = entries(on: day).first { open(next.id) } else { newDraft(on: day) }
        } catch {
            notice = "This entry could not be deleted."
        }
    }

    func restoreDeleted(_ id: UUID) async {
        guard let library else { return }
        do {
            let entry = try await library.restoreDeleted(id: id)
            apply(await library.indexed(entry))
            notice = "Restored the entry."
        } catch {
            notice = "That entry could not be restored."
        }
    }

    func saveContents() {
        guard let library else { return }
        let contents = contents
        Task {
            do { try await library.saveContents(contents) } catch { self.notice = "Dayleaf couldn’t save journal settings." }
        }
    }

    // MARK: Journals

    func addJournal(name: String, color: JournalColor) -> Journal {
        let journal = Journal(name: name, color: color)
        contents.journals.append(journal)
        saveContents()
        return journal
    }

    func updateJournal(_ journal: Journal) {
        guard let i = contents.journals.firstIndex(where: { $0.id == journal.id }) else { return }
        contents.journals[i] = journal
        saveContents()
    }

    /// Deletes a journal after moving its entries to another one. Entries are never deleted with a journal.
    func deleteJournal(_ id: UUID, moveTo target: UUID) async {
        guard let library, id != target else { return }
        let affected = summaries.filter { $0.journalID == id }.map(\.id)
        await document?.saveNow()
        for entryID in affected {
            guard var entry = try? await library.loadEntry(id: entryID) else { continue }
            entry.journalID = target
            await persist(entry)
        }
        if document?.entry.journalID == id { document?.entry.journalID = target }
        contents.journals.removeAll { $0.id == id }
        if contents.defaultJournalID == id { contents.defaultJournalID = target }
        if journalFilter == id { journalFilter = nil }
        saveContents()
    }

    // MARK: Quick entry

    /// Saves a quick note. Unlocked: a new entry today. Locked: sealed to the journal's public key until unlock.
    func saveQuickNote(_ text: String, journal: UUID?) async -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        if phase == .open {
            let entry = Entry(journalID: journal ?? defaultJournalID, day: .today, body: trimmed)
            // Not written: the panel keeps the text and says so.
            guard await persist(entry) else { return false }
            if place == .today, document?.isDraft == true, document?.entry.body.isEmpty == true { open(entry.id) }
            return true
        }
        guard let library else { return false }
        do {
            try library.writeInbox(QuickNote(journalID: journal, day: .today, text: trimmed))
            return true
        } catch {
            return false
        }
    }
}

/// The entry open in the editor. Autosaves half a second after the last change, and immediately when asked.
@MainActor
@Observable
final class EntryDocument {
    var entry: Entry
    private(set) var isDraft: Bool
    /// Bumped when the body changes from outside the editor (a template, a restored version), so the editor reloads.
    private(set) var externalRevision = 0
    private weak var model: AppModel?
    private var saveTask: Task<Void, Never>?
    private(set) var isDirty = false

    init(entry: Entry, isDraft: Bool, model: AppModel) {
        self.entry = entry
        self.isDraft = isDraft
        self.model = model
    }

    /// Called by the editor on every change.
    func editorChanged(body: String) {
        guard body != entry.body else { return }
        entry.body = body
        markChanged()
    }

    func replaceBody(_ body: String) {
        entry.body = body
        externalRevision += 1
        markChanged()
    }

    func markChanged() {
        entry.modifiedAt = Date()
        isDirty = true
        scheduleSave()
    }

    /// Saves at most 0.4 s after the first unsaved change, even while typing continues, so a force quit loses
    /// well under a second of writing.
    func scheduleSave() {
        guard saveTask == nil else { return }
        // Holds on to the document until it is saved, also when another entry has taken its place.
        let delay = retryDelay ?? .milliseconds(400)
        saveTask = Task {
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            self.saveTask = nil
            await self.saveNow()
        }
    }

    /// Longer after a save that failed, such as on a full disk.
    private var retryDelay: Duration?

    /// What is not on disk yet, if anything (used when quitting, where waiting for `saveNow` isn't possible).
    var unsavedEntry: Entry? { isDirty && !isEmptyDraft ? entry : nil }

    /// Drafts become entries only once they have something in them.
    private var isEmptyDraft: Bool { isDraft && entry.isEmpty && entry.tags.isEmpty && !entry.starred }

    func cancelSave() {
        saveTask?.cancel()
        saveTask = nil
        isDirty = false
    }

    func saveNow() async {
        saveTask?.cancel()
        saveTask = nil
        guard isDirty, let model else { return }
        if isEmptyDraft { return }
        isDirty = false
        isDraft = false
        let snapshot = entry
        guard await model.persist(snapshot) else {
            isDirty = true
            // Tried again while the journal is open; once it is locked the library holds the text, encrypted.
            if model.isOpen {
                retryDelay = .seconds(5)
                scheduleSave()
            }
            return
        }
        retryDelay = nil
        if model.selectedEntryID == nil || model.selectedEntryID != snapshot.id, model.document === self {
            model.selectedEntryID = snapshot.id
        }
    }
}
