import Foundation
import Testing
@testable import DayleafCore

/// What must hold when something goes wrong: a full disk, a damaged file, an export made to do harm.
@Suite("Safety")
struct SafetyTests {
    private func makeLibrary() throws -> (Library, URL) {
        let root = temporaryFolder()
        return (try Library.create(at: root, passphrase: "long enough", iterations: testIterations).0, root)
    }

    /// Makes the folder refuse new files, as a full disk does.
    private func setWritable(_ writable: Bool, _ url: URL) throws {
        try FileManager.default.setAttributes([.posixPermissions: writable ? 0o755 : 0o555], ofItemAtPath: url.path)
    }

    @Test func textThatCannotBeWrittenIsKeptUntilItCan() async throws {
        let (library, root) = try makeLibrary()
        var entry = Entry(journalID: UUID(), day: .today, body: "first")
        try await library.save(entry)
        entry.body = "written on a full disk"
        try setWritable(false, library.entriesURL)
        await #expect(throws: (any Error).self) { try await library.save(entry) }
        #expect(await library.writeUnwritten() == false)
        // Still the newest text, and still there after locking.
        #expect(try await library.loadEntry(id: entry.id).body == entry.body)
        await library.lock()
        await #expect(throws: VaultError.locked) { try await library.loadEntry(id: entry.id) }
        try setWritable(true, library.entriesURL)
        try await library.unlock(passphrase: "long enough")
        #expect(try await library.refreshIndex(nil).index.entries.count == 1)
        let reopened = try Library.open(at: root)
        try await reopened.unlock(passphrase: "long enough")
        #expect(try await reopened.loadEntry(id: entry.id).body == entry.body)
    }

    @Test func oneUnreadableFileDoesNotHideTheOthers() async throws {
        let (library, _) = try makeLibrary()
        let good = Entry(journalID: UUID(), day: .today, body: "good")
        let bad = Entry(journalID: UUID(), day: .today, body: "bad")
        try await library.save(good)
        try await library.save(bad)
        let url = library.entryURL(bad.id)
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: url.path)
        let (index, _, damaged) = try await library.refreshIndex(nil)
        #expect(index.entries.map(\.summary.id) == [good.id])
        #expect(damaged.count == 1)
        #expect(FileManager.default.fileExists(atPath: url.path), "it stays where it is")
        let all = try await library.readAllEntries()
        #expect(all.entries.count == 1)
        #expect(all.unreadable == 1)
    }

    @Test func journalsWithTheSameNameDoNotOverwriteEachOther() async throws {
        let (library, root) = try makeLibrary()
        let journals = [Journal(name: "Work/Home", color: .leaf), Journal(name: "Work Home", color: .clay), Journal(name: "work home", color: .plum)]
        let contents = LibraryContents(journals: journals, templates: [], prompts: [], defaultJournalID: nil)
        let created = Date(timeIntervalSince1970: 1_790_000_000)
        let entries = journals.map { Entry(journalID: $0.id, day: DayKey(date: created), createdAt: created, body: "Same title\n\nFrom \($0.id)") }
        let result = try await library.exportMarkdown(entries, contents: contents, to: root.deletingLastPathComponent()) { _ in }
        let walker = FileManager.default.enumerator(at: result.folder, includingPropertiesForKeys: nil)!
        let files = walker.compactMap { $0 as? URL }.filter { $0.pathExtension == "md" }
        #expect(files.count == 3)
    }

    @Test func stoppingAnImportLeavesNoEntriesWithoutAJournal() async throws {
        let (library, root) = try makeLibrary()
        let folder = root.deletingLastPathComponent().appendingPathComponent("import")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for n in 1...40 { try "---\njournal: Trip\n---\nDay \(n)".write(to: folder.appendingPathComponent("2026-01-\(10 + n % 20) \(n).md"), atomically: true, encoding: .utf8) }
        let plan = try MarkdownFolderImporter.plan(from: folder)
        let contents = try await library.loadContents()
        let task = Task { try await library.importPlan(plan, contents: contents, fallbackJournal: contents.journals[0].id) { done in
            if done > 0.3 { withUnsafeCurrentTask { $0?.cancel() } }
        } }
        await #expect(throws: CancellationError.self) { try await task.value }
        let known = Set(try await library.loadContents().journals.map(\.id))
        let entries = try await library.allEntries()
        #expect(!entries.isEmpty && entries.count < 40)
        #expect(entries.allSatisfy { known.contains($0.journalID) })
    }

    // MARK: Days

    @Test func daysAreGregorianWhateverTheMacUses() throws {
        #expect(Calendar.journal.identifier == .gregorian)
        let created = try #require(ISO8601DateFormatter().date(from: "2026-11-20T10:00:00Z"))
        let day = DayKey(date: created)
        for identifier in [Calendar.Identifier.buddhist, .japanese, .republicOfChina, .hebrew, .islamicUmmAlQura, .persian, .indian] {
            var calendar = Calendar(identifier: identifier)
            calendar.timeZone = Calendar.journal.timeZone
            // As version 1.0 stored it on a Mac with this calendar.
            let stored = DayKey(date: created, calendar: calendar)
            #expect(stored.inJournalCalendar(createdAt: created) == day, "\(identifier): \(stored)")
        }
        #expect(day.inJournalCalendar(createdAt: created) == day)
        // A day chosen in the past stays what it is.
        let past = DayKey(year: 1984, month: 5, day: 2)
        #expect(past.inJournalCalendar(createdAt: created) == past)
    }

    @Test func daysSurviveClockChangesAndLeapYears() throws {
        for name in ["America/New_York", "Asia/Dhaka", "Africa/Cairo", "Pacific/Apia", "America/Santiago"] {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = try #require(TimeZone(identifier: name))
            var day = DayKey(year: 2011, month: 12, day: 1)
            var seen = Set<DayKey>()
            for _ in 0..<1200 {
                let next = day.adding(days: 1, calendar: calendar)
                #expect(next > day, "\(name) \(day)")
                #expect(seen.insert(next).inserted)
                day = next
            }
        }
    }

    // MARK: Archives

    /// A zip with one entry whose sizes are whatever the directory claims.
    private func zip(method: UInt16, stored: Data, claimed: UInt32) -> Data {
        var data = Data()
        func put16(_ values: UInt16...) { for value in values { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } } }
        func put32(_ values: UInt32...) { for value in values { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } } }
        let name = Data("Journal.json".utf8), size = UInt32(stored.count), nameLength = UInt16(name.count)
        put32(0x0403_4B50)
        put16(20, 0, method)
        put32(0, 0, size, claimed)
        put16(nameLength, 0)
        data.append(name)
        data.append(stored)
        let directory = UInt32(data.count)
        put32(0x0201_4B50)
        put16(20, 20, 0, method)
        put32(0, 0, size, claimed)
        put16(nameLength, 0, 0, 0, 0)
        put32(0, 0)
        data.append(name)
        let end = UInt32(data.count)
        put32(0x0605_4B50)
        put16(0, 0, 1, 1)
        put32(end - directory, directory)
        put16(0)
        return data
    }

    @Test func zipsThatLieAboutTheirSizes() throws {
        for data in [zip(method: 8, stored: Data(), claimed: 100), zip(method: 8, stored: Data([3, 0]), claimed: 0xFFFF_FFF0)] {
            let reader = try ZipReader(data: data)
            let item = try #require(reader.item(named: "Journal.json"))
            #expect(throws: ZipReader.ZipError.self) { try reader.contents(of: item) }
        }
        var generator = SystemRandomNumberGenerator()
        let good = zip(method: 0, stored: Data("{\"entries\":[]}".utf8), claimed: 14)
        for _ in 0..<3_000 {
            var bytes = good
            for _ in 0..<3 { bytes[Int.random(in: 0..<bytes.count, using: &generator)] = .random(in: 0...255, using: &generator) }
            if let reader = try? ZipReader(data: bytes) { for item in reader.items { _ = try? reader.contents(of: item) } }
        }
    }

    @Test func importedNamesCannotLeaveTheirFolder() throws {
        let folder = temporaryFolder("export")
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("photos"), withIntermediateDirectories: true)
        try Data("secret".utf8).write(to: folder.deletingLastPathComponent().appendingPathComponent("private.txt"))
        let json = #"{"entries":[{"creationDate":"2026-01-01T10:00:00Z","text":"Hi","photos":[{"identifier":"A","md5":"../../private","type":"txt"}]}]}"#
        try Data(json.utf8).write(to: folder.appendingPathComponent("Journal.json"))
        #expect(try DayOneImporter.plan(from: folder).attachmentCount == 0)
    }

    @Test func aDamagedLibraryFileIsReportedNotTrusted() throws {
        let (_, root) = try makeLibrary()
        let url = root.appendingPathComponent("library.json")
        var object = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
        var kdf = object["kdf"] as! [String: Any]
        kdf["iterations"] = -1
        object["kdf"] = kdf
        try JSONSerialization.data(withJSONObject: object).write(to: url)
        #expect(throws: VaultError.damaged("library.json")) { try Library.open(at: root) }
    }
}
