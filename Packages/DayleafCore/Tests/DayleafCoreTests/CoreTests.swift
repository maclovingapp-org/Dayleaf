import Foundation
import Testing
@testable import DayleafCore

func temporaryFolder(_ name: String = "lib") -> URL {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("DayleafTests-\(UUID().uuidString)", isDirectory: true)
        .appendingPathComponent(name, isDirectory: true)
    return url
}

func fixtureURL(_ name: String) -> URL {
    Bundle.module.url(forResource: "Fixtures", withExtension: nil)!.appendingPathComponent(name)
}

/// Fast key stretching for tests; the app uses KeyDerivation.defaultIterations.
let testIterations = 2_000

@Suite("Markdown")
struct MarkdownTests {
    @Test func classifiesBlocks() {
        #expect(MarkdownLine.classify("# Title").kind == .heading(level: 1))
        #expect(MarkdownLine.classify("### Third").kind == .heading(level: 3))
        #expect(MarkdownLine.classify("#hashtag").kind == .body)
        #expect(MarkdownLine.classify("- item").kind == .bullet)
        #expect(MarkdownLine.classify("  * nested").kind == .bullet)
        #expect(MarkdownLine.classify("12. twelfth").kind == .ordered(number: 12))
        #expect(MarkdownLine.classify("- [ ] todo").kind == .checklist(checked: false))
        #expect(MarkdownLine.classify("- [x] done").kind == .checklist(checked: true))
        #expect(MarkdownLine.classify("- [ ]").kind == .checklist(checked: false))
        #expect(MarkdownLine.classify("> quoted").kind == .quote)
        #expect(MarkdownLine.classify("---").kind == .rule)
        #expect(MarkdownLine.classify("Plain words").kind == .body)
        let box = MarkdownLine.classify("- [ ] todo").boxRange
        #expect(box == NSRange(location: 2, length: 3))
    }

    @Test func findsInlineSpans() {
        let line = "Some **bold**, *italic*, `code` and [a link](https://example.com) or https://macloving.app." as NSString
        let kinds = MarkdownInline.spans(in: line).map(\.kind)
        #expect(kinds == [.bold, .italic, .code, .link(url: "https://example.com"), .link(url: "https://macloving.app")])
        #expect(MarkdownInline.spans(in: "snake_case_name stays" as NSString).isEmpty)
        #expect(MarkdownInline.spans(in: "2 * 3 * 4" as NSString).isEmpty)
    }

    @Test func continuesLists() {
        #expect(MarkdownLine.continuation(after: "- milk") == .continueWith("- "))
        #expect(MarkdownLine.continuation(after: "- [x] milk") == .continueWith("- [ ] "))
        #expect(MarkdownLine.continuation(after: "3. three") == .continueWith("4. "))
        #expect(MarkdownLine.continuation(after: "- ") == .endList)
        #expect(MarkdownLine.continuation(after: "plain") == .none)
    }

    @Test func titlesSnippetsAndPlainText() {
        let body = "# A **good** day\n\nWalked to the [river](https://x.y).\n- [x] Called Sam\n"
        #expect(MarkdownText.title(of: body) == "A good day")
        #expect(MarkdownText.snippet(of: body, skippingTitle: true) == "Walked to the river. Called Sam")
        #expect(MarkdownText.wordCount(of: "One two, three-four.") == 4)
        #expect(MarkdownText.unescape("Done\\. Really\\!") == "Done. Really!")
    }

    @Test func attachmentMarkupRoundTrips() {
        let id = UUID()
        let markup = AttachmentMarkup.markup(id: id, caption: "Sunset [over] the bay")
        let ref = AttachmentMarkup.parseLine(markup)
        #expect(ref?.id == id)
        #expect(ref?.caption == "Sunset [over] the bay")
        #expect(MarkdownLine.classify(markup).kind == .attachment(id: id, caption: "Sunset [over] the bay"))
        let body = "Before\n\(markup)\nAfter"
        #expect(AttachmentMarkup.references(in: body).map(\.id) == [id])
        #expect(AttachmentMarkup.rewrite(body) { _ in "X" } == "Before\nX\nAfter")
    }
}

@Suite("Encryption and the library")
struct LibraryTests {
    @Test func recoveryKeyFormat() {
        let key = RecoveryKey.generate()
        #expect(key.count == 39)
        #expect(key.split(separator: "-").count == 8)
        #expect(RecoveryKey.normalize(key.lowercased().replacingOccurrences(of: "-", with: " ")) != nil)
        #expect(RecoveryKey.normalize("too short") == nil)
    }

    @Test func envelopeRejectsTamperingAndNewerFormats() throws {
        let key = KeyDerivation(iterations: 1000).deriveKey(from: "a passphrase")
        let sealed = try Envelope.seal(Data("hello".utf8), kind: .entry, identity: "A", key: key)
        #expect(try Envelope.open(sealed, kind: .entry, identity: "A", key: key) == Data("hello".utf8))
        #expect(throws: VaultError.self) { try Envelope.open(sealed, kind: .entry, identity: "B", key: key) }
        var tampered = sealed
        tampered[tampered.count - 1] ^= 0xFF
        #expect(throws: VaultError.damaged("authentication failed")) { try Envelope.open(tampered, kind: .entry, identity: "A", key: key) }
        var newer = sealed
        newer[4] = 9
        #expect(throws: VaultError.newerFormat(9)) { try Envelope.open(newer, kind: .entry, identity: "A", key: key) }
    }

    @Test func createLockUnlockAndChangePassphrase() async throws {
        let root = temporaryFolder()
        let (library, recovery) = try Library.create(at: root, passphrase: "correct horse", iterations: testIterations)
        let journal = try await library.loadContents().journals[0]
        let entry = Entry(journalID: journal.id, day: DayKey(year: 2026, month: 11, day: 13), body: "# Secret\n\nNobody reads this.")
        try await library.save(entry)

        // Nothing readable on disk.
        let raw = try Data(contentsOf: root.appendingPathComponent("Entries/\(entry.id.uuidString).dlf"))
        #expect(String(data: raw, encoding: .utf8)?.contains("Nobody") != true)
        #expect(raw.range(of: Data("Nobody".utf8)) == nil)

        await library.lock()
        await #expect(throws: VaultError.locked) { try await library.loadEntry(id: entry.id) }

        let reopened = try Library.open(at: root)
        await #expect(throws: VaultError.wrongPassphrase) { try await reopened.unlock(passphrase: "wrong horse") }
        try await reopened.unlock(passphrase: "correct horse")
        #expect(try await reopened.loadEntry(id: entry.id).body == entry.body)

        // Touch ID path: the raw master key unlocks.
        let master = try await reopened.masterKeyData()
        try await reopened.changePassphrase(to: "battery staple")
        await reopened.lock()
        await #expect(throws: VaultError.wrongPassphrase) { try await reopened.unlock(passphrase: "correct horse") }
        try await reopened.unlock(passphrase: "battery staple")
        await reopened.lock()
        try await reopened.unlock(masterKey: master)
        await #expect(throws: VaultError.wrongPassphrase) { try await reopened.unlock(masterKey: Data(repeating: 1, count: 32)) }

        // Recovery key resets the passphrase.
        await reopened.lock()
        await #expect(throws: VaultError.wrongRecoveryKey) { try await reopened.unlock(recoveryKey: RecoveryKey.generate()) }
        try await reopened.resetPassphrase(recoveryKey: recovery.lowercased(), newPassphrase: "new passphrase")
        await reopened.lock()
        try await reopened.unlock(passphrase: "new passphrase")
        #expect(try await reopened.loadEntry(id: entry.id).body == entry.body)

        // A new recovery key replaces the old one.
        let fresh = try await reopened.regenerateRecoveryKey()
        await reopened.lock()
        await #expect(throws: VaultError.wrongRecoveryKey) { try await reopened.unlock(recoveryKey: recovery) }
        try await reopened.unlock(recoveryKey: fresh)
    }

    @Test func refusesShortPassphraseAndNewerLibraries() throws {
        #expect(throws: VaultError.passphraseTooShort) { try Library.create(at: temporaryFolder(), passphrase: "short") }
        let root = temporaryFolder()
        _ = try Library.create(at: root, passphrase: "long enough", iterations: testIterations)
        let metaURL = root.appendingPathComponent("library.json")
        var object = try JSONSerialization.jsonObject(with: Data(contentsOf: metaURL)) as! [String: Any]
        object["format"] = 7
        try JSONSerialization.data(withJSONObject: object).write(to: metaURL)
        #expect(throws: VaultError.newerFormat(7)) { try Library.open(at: root) }
    }

    @Test func historyKeepsEarlierVersions() async throws {
        let (library, _) = try Library.create(at: temporaryFolder(), passphrase: "long enough", iterations: testIterations)
        await library.setHistoryInterval(0)
        var entry = Entry(journalID: UUID(), day: .today, body: "first")
        try await library.save(entry)
        try await Task.sleep(for: .milliseconds(20))
        entry.body = "second"
        try await library.save(entry)
        try await Task.sleep(for: .milliseconds(20))
        entry.body = "third"
        try await library.save(entry)
        let versions = await library.historyVersions(for: entry.id)
        #expect(versions.count == 2)
        #expect(try await library.loadHistoryVersion(versions[0], of: entry.id).body == "second")
        #expect(try await library.loadHistoryVersion(versions[1], of: entry.id).body == "first")
    }

    @Test func damagedEntriesAreSetAsideNotDropped() async throws {
        let root = temporaryFolder()
        let (library, _) = try Library.create(at: root, passphrase: "long enough", iterations: testIterations)
        let good = Entry(journalID: UUID(), day: .today, body: "good")
        let bad = Entry(journalID: UUID(), day: .today, body: "bad")
        try await library.save(good)
        try await library.save(bad)
        let badURL = root.appendingPathComponent("Entries/\(bad.id.uuidString).dlf")
        var data = try Data(contentsOf: badURL)
        data[data.count / 2] ^= 0x55
        try data.write(to: badURL)
        let (index, _, damaged) = try await library.refreshIndex(nil)
        #expect(index.entries.map(\.summary.id) == [good.id])
        #expect(damaged.count == 1)
        #expect(FileManager.default.fileExists(atPath: damaged[0].movedTo!.path))
        #expect(library.damagedCount == 1)
    }

    @Test func deleteAndRestore() async throws {
        let (library, _) = try Library.create(at: temporaryFolder(), passphrase: "long enough", iterations: testIterations)
        let entry = Entry(journalID: UUID(), day: .today, body: "keep me")
        try await library.save(entry)
        try await library.delete(entryID: entry.id)
        await #expect(throws: VaultError.notFound) { try await library.loadEntry(id: entry.id) }
        #expect(try await library.deletedEntries().map(\.entry.id) == [entry.id])
        try await library.purgeDeleted() // younger than 30 days: kept
        #expect(try await library.restoreDeleted(id: entry.id).body == "keep me")
        try await library.delete(entryID: entry.id)
        try await library.purgeDeleted(now: Date().addingTimeInterval(31 * 24 * 3600))
        #expect(try await library.deletedEntries().isEmpty)
    }

    @Test func quickNotesWhileLocked() async throws {
        let root = temporaryFolder()
        let (library, _) = try Library.create(at: root, passphrase: "long enough", iterations: testIterations)
        await library.lock()
        let note = QuickNote(journalID: nil, day: .today, text: "Written while locked")
        try library.writeInbox(note)
        let raw = try Data(contentsOf: root.appendingPathComponent("Inbox/\(note.id.uuidString).dlq"))
        #expect(raw.range(of: Data("Written".utf8)) == nil)
        await #expect(throws: VaultError.locked) { try await library.pendingInbox() }
        try await library.unlock(passphrase: "long enough")
        let pending = try await library.pendingInbox()
        #expect(pending.map(\.text) == ["Written while locked"])
        await library.removeInbox(note.id)
        #expect(try await library.pendingInbox().isEmpty)
    }
}

extension Library {
    func setHistoryInterval(_ value: TimeInterval) { historyInterval = value }
}
