@testable import DayleafCore
import Foundation
import Testing
@testable import Dayleaf

/// Text must reach the disk, or stay in the app, whatever happens around it. Each test has its own library in a
/// temporary folder.
@MainActor
@Suite("Saving", .serialized)
struct SavingTests {
    private func makeModel() async throws -> (AppModel, Library, URL) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("DayleafSaving-\(UUID().uuidString)/Library", isDirectory: true)
        _ = try Library.create(at: root, passphrase: "long enough", iterations: 1_000)
        let model = AppModel(settings: AppSettings(defaults: UserDefaults(suiteName: "DayleafTests-\(UUID().uuidString)")!), root: root)
        model.settings.useTouchID = false
        await model.start()
        await model.unlock(passphrase: "long enough")
        #expect(model.isOpen)
        return (model, try #require(model.library), root)
    }

    private func setWritable(_ writable: Bool, _ url: URL) throws {
        try FileManager.default.setAttributes([.posixPermissions: writable ? 0o755 : 0o555], ofItemAtPath: url.path)
    }

    private func bodies(_ root: URL) async throws -> [String] {
        let library = try Library.open(at: root)
        try await library.unlock(passphrase: "long enough")
        return try await library.allEntries().map(\.body)
    }

    @Test func aFailedSaveIsTriedAgain() async throws {
        let (model, library, root) = try await makeModel()
        let document = try #require(model.document)
        try setWritable(false, library.entriesURL)
        document.editorChanged(body: "Written on a full disk")
        await document.saveNow()
        #expect(document.isDirty)
        #expect(model.saveBeforeQuit() == false)
        try setWritable(true, library.entriesURL)
        await document.saveNow()
        #expect(!document.isDirty)
        #expect(try await bodies(root) == ["Written on a full disk"])
    }

    @Test func lockingOnAFullDiskKeepsTheText() async throws {
        let (model, library, root) = try await makeModel()
        try #require(model.document).editorChanged(body: "Typed just before the Mac slept")
        try setWritable(false, library.entriesURL)
        await model.lock()
        #expect(model.document == nil)
        try setWritable(true, library.entriesURL)
        await model.unlock(passphrase: "long enough")
        #expect(model.saveBeforeQuit())
        #expect(try await bodies(root) == ["Typed just before the Mac slept"])
    }

    @Test func aQuickNoteIsKeptUntilItIsAnEntry() async throws {
        let (model, library, root) = try await makeModel()
        await model.lock()
        #expect(await model.saveQuickNote("Remember this", journal: nil))
        try setWritable(false, library.entriesURL)
        await model.unlock(passphrase: "long enough")
        try await Task.sleep(for: .milliseconds(800))
        #expect(try await library.pendingInbox().count == 1, "the note must not be removed before it is saved")
        await model.lock()
        try setWritable(true, library.entriesURL)
        await model.unlock(passphrase: "long enough")
        for _ in 0..<100 where !(try await library.pendingInbox().isEmpty) { try await Task.sleep(for: .milliseconds(50)) }
        #expect(try await library.pendingInbox().isEmpty)
        #expect(try await bodies(root) == ["Remember this"])
    }

    @Test func quittingRightAfterTypingSaves() async throws {
        let (model, _, root) = try await makeModel()
        try #require(model.document).editorChanged(body: "Last words")
        #expect(model.saveBeforeQuit())
        #expect(try await bodies(root) == ["Last words"])
    }

    @Test func aRefreshKeepsWhatWasSavedMeanwhile() {
        func item(_ body: String) -> IndexedEntry {
            IndexedEntry(summary: EntrySummary(entry: Entry(journalID: UUID(), day: .today, body: body)), terms: body, fileStamp: Date())
        }
        let old = item("old"), deleted = item("deleted"), new = item("new"), found = item("found on disk")
        let merged = AppModel.merged([old, deleted, found], with: [old.summary.id: old, new.summary.id: new], since: [old, deleted])
        #expect(Set(merged.map(\.terms)) == ["old", "new", "found on disk"])
    }

    @Test func openedAttachmentsStayInTheirFolder() throws {
        #expect(TemporaryFiles.safeName("../../Library/library.json") == "library.json")
        #expect(TemporaryFiles.safeName("..") == "Attachment")
        #expect(TemporaryFiles.safeName("Photo 1.jpg") == "Photo 1.jpg")
    }
}
