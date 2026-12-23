import Foundation
import Testing
@testable import DayleafCore

@Suite("Search")
struct SearchTests {
    func item(_ body: String, day: DayKey, tags: [String] = [], starred: Bool = false, photos: Int = 0,
              journal: UUID = UUID()) -> IndexedEntry {
        var entry = Entry(journalID: journal, day: day, body: body, tags: tags, starred: starred)
        entry.attachments = (0..<photos).map { _ in AttachmentInfo(filename: "p.jpg", kind: .image, byteCount: 1) }
        return IndexedEntry(summary: EntrySummary(entry: entry), terms: SearchTerms.terms(for: entry), fileStamp: Date())
    }

    @Test func matchesPrefixesAccentsAndFilters() {
        let work = UUID()
        let index = SearchIndex([
            item("Café by the **river**", day: DayKey(year: 2026, month: 1, day: 5), tags: ["walks"]),
            item("Rivers and bridges", day: DayKey(year: 2025, month: 6, day: 1), starred: true, photos: 1),
            item("Budget meeting", day: DayKey(year: 2026, month: 2, day: 1), journal: work),
        ])
        #expect(index.search(SearchQuery(text: "cafe")).count == 1)
        #expect(index.search(SearchQuery(text: "riv")).count == 2)
        #expect(index.search(SearchQuery(text: "riv bridg")).count == 1)
        #expect(index.search(SearchQuery(text: "riv", starredOnly: true)).count == 1)
        #expect(index.search(SearchQuery(text: "", photosOnly: true)).count == 1)
        #expect(index.search(SearchQuery(tags: ["Walks"])).count == 1)
        #expect(index.search(SearchQuery(journalIDs: [work])).map(\.title) == ["Budget meeting"])
        #expect(index.search(SearchQuery(from: DayKey(year: 2026, month: 1, day: 1))).count == 2)
        #expect(index.search(SearchQuery(text: "nothing")).isEmpty)
        // Newest first.
        #expect(index.search(SearchQuery()).map(\.day.year) == [2026, 2026, 2025])
    }

    @Test func searchesTenThousandEntriesQuickly() {
        let items = Fixtures.entries(count: 10_000, endDay: DayKey(year: 2026, month: 11, day: 13), photoEvery: 0)
            .map { IndexedEntry(summary: EntrySummary(entry: $0.entry), terms: SearchTerms.terms(for: $0.entry), fileStamp: Date()) }
        let index = SearchIndex(items)
        let queries = ["river", "the", "s", "garden walks", "coffee step", "pressed"]
        let clock = ContinuousClock()
        for text in queries {
            var results: [EntrySummary] = []
            let elapsed = clock.measure { results = index.search(SearchQuery(text: text)) }
            #expect(elapsed < .milliseconds(200), "\(text): \(elapsed)")
            _ = results
        }
        let filtered = clock.measure { _ = index.search(SearchQuery(text: "", tags: ["garden"], starredOnly: true)) }
        #expect(filtered < .milliseconds(200))
    }

    @Test func onThisDayAndWritingDays() {
        let today = DayKey(year: 2026, month: 11, day: 13)
        let items = [
            item("a", day: DayKey(year: 2024, month: 11, day: 13)),
            item("b", day: DayKey(year: 2025, month: 11, day: 13)),
            item("c", day: DayKey(year: 2025, month: 11, day: 12)),
            item("d", day: today),
        ].map(\.summary)
        #expect(WritingDays.onThisDay(today, in: items).map(\.year) == [2025, 2024])
        #expect(WritingDays.count(in: items, year: 2025, month: 11) == 2)
    }

    @Test func highlightsMatches() {
        let text = "Rivers run past the Café"
        let ranges = SearchHighlight.ranges(of: ["riv", "cafe"], in: text)
        #expect(ranges.map { String(text[$0]) } == ["Riv", "Café"])
    }
}

@Suite("Import and export")
struct ImportExportTests {
    @Test func zipReaderReadsDeflatedArchive() throws {
        let zip = try ZipReader(url: fixtureURL("DayOneExport.zip"))
        let journal = try #require(zip.item(named: "Journal.json"))
        let data = try zip.contents(of: journal)
        #expect(String(data: data, encoding: .utf8)?.contains("sweet peas") == true)
    }

    @Test func readsDayOneZipAndFolderTheSame() throws {
        let fromZip = try DayOneImporter.plan(from: fixtureURL("DayOneExport.zip"))
        let fromFolder = try DayOneImporter.plan(from: fixtureURL("DayOne"))
        #expect(fromZip.entries.count == 3)
        #expect(fromFolder.entries.count == 3)
        #expect(Set(fromZip.journalNames) == ["Journal", "Travel"])
        let garden = try #require(fromZip.entries.first { $0.entry.tags.contains("garden") })
        #expect(garden.entry.starred)
        #expect(garden.entry.day == DayKey(year: 2024, month: 3, day: 14))
        #expect(garden.entry.body.contains("Planted the sweet peas. The soil was finally dry enough!"))
        #expect(garden.attachments.count == 1)
        #expect(AttachmentMarkup.references(in: garden.entry.body).map(\.id) == [garden.attachments[0].info.id])
        // 22:15 UTC on 2 November is still 2 November in New York.
        let late = try #require(fromZip.entries.first { $0.entry.tags == ["reading"] })
        #expect(late.entry.day == DayKey(year: 2024, month: 11, day: 2))
        #expect(late.entry.id == UUID(uuidString: "0F1E2D3C-4B5A-6978-8796-A5B4C3D2E1F0"))
    }

    /// Acceptance journey 3: import a Day One export, export everything to Markdown, compare.
    @Test func dayOneImportThenMarkdownExportMatches() async throws {
        let root = temporaryFolder()
        let (library, _) = try Library.create(at: root, passphrase: "long enough", iterations: testIterations)
        let contents = try await library.loadContents()
        let plan = try DayOneImporter.plan(from: fixtureURL("DayOneExport.zip"))
        let result = try await library.importPlan(plan, contents: contents, fallbackJournal: contents.journals[0].id) { _ in }
        #expect(result.entriesAdded == 3)
        #expect(result.attachmentsAdded == 1)
        #expect(result.problems.isEmpty)
        #expect(Set(result.contents.journals.map(\.name)) == ["Personal", "Journal", "Travel"])

        // Importing again adds nothing.
        let again = try await library.importPlan(plan, contents: result.contents, fallbackJournal: contents.journals[0].id) { _ in }
        #expect(again.entriesAdded == 0)
        #expect(again.entriesSkippedAsDuplicates == 3)

        let entries = try await library.allEntries()
        let out = temporaryFolder("export")
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let export = try await library.exportMarkdown(entries, contents: result.contents, to: out) { _ in }
        #expect(export.entryCount == 3)
        #expect(export.attachmentCount == 1)

        let journalFolder = export.folder.appendingPathComponent("Journal")
        let files = try FileManager.default.contentsOfDirectory(atPath: journalFolder.path).filter { $0.hasSuffix(".md") }.sorted()
        #expect(files.count == 2)
        let garden = try String(contentsOf: journalFolder.appendingPathComponent(files[0]), encoding: .utf8)
        #expect(garden.contains("date: 2024-03-14"))
        #expect(garden.contains("tags: [garden, spring]"))
        #expect(garden.contains("starred: true"))
        #expect(garden.contains("# First warm morning"))
        #expect(garden.contains("Planted the sweet peas. The soil was finally dry enough!"))
        #expect(garden.contains("- [x] Water the seedlings"))
        let attachmentLine = try #require(garden.split(separator: "\n").first { $0.hasPrefix("![") })
        let path = String(attachmentLine.split(separator: "(")[1].dropLast()).removingPercentEncoding!
        let exportedPhoto = try Data(contentsOf: journalFolder.appendingPathComponent(path))
        let originalPhoto = try Data(contentsOf: fixtureURL("DayOne/photos/4f2a9c1e8b7d6a5f4e3d2c1b0a998877.jpeg"))
        #expect(exportedPhoto == originalPhoto)

        // And the Markdown export imports back with the same text, tags, date and photo.
        let reimport = try MarkdownFolderImporter.plan(from: export.folder)
        #expect(reimport.entries.count == 3)
        let back = try #require(reimport.entries.first { $0.entry.tags.contains("garden") })
        #expect(back.entry.day == DayKey(year: 2024, month: 3, day: 14))
        #expect(back.entry.starred)
        #expect(back.journalName == "Journal")
        #expect(back.attachments.count == 1)
        #expect(MarkdownText.plainText(of: back.entry.body).contains("Planted the sweet peas."))
    }

    @Test func readsMarkdownAndTextFolders() throws {
        let plan = try MarkdownFolderImporter.plan(from: fixtureURL("MarkdownFolder"))
        #expect(plan.entries.count == 3)
        let morning = try #require(plan.entries.first { $0.entry.title == "Morning pages" })
        #expect(morning.entry.day == DayKey(year: 2023, month: 5, day: 1))
        #expect(morning.entry.tags == ["mornings", "ideas"])
        #expect(morning.entry.starred)
        #expect(morning.journalName == "Notebook")
        #expect(morning.attachments.first?.info.kind == .image)
        #expect(AttachmentMarkup.references(in: morning.entry.body).first?.caption == "The harbour at dawn")
        let text = try #require(plan.entries.first { $0.entry.body.hasPrefix("Just a plain note") })
        #expect(text.entry.day == DayKey(year: 2022, month: 12, day: 24))
    }

    @Test func jsonExportDescribesEverything() async throws {
        let (library, _) = try Library.create(at: temporaryFolder(), passphrase: "long enough", iterations: testIterations)
        let contents = try await library.loadContents()
        let attachment = AttachmentInfo(filename: "leaf.png", kind: .image, byteCount: 3)
        try await library.saveAttachment(Data([1, 2, 3]), id: attachment.id)
        let entry = Entry(journalID: contents.journals[0].id, day: DayKey(year: 2026, month: 4, day: 2),
                          body: "Hello\n" + AttachmentMarkup.markup(id: attachment.id, caption: "A leaf"),
                          tags: ["one"], starred: true, attachments: [attachment])
        try await library.save(entry)
        let out = temporaryFolder("json")
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let result = try await library.exportJSON([entry], contents: contents, to: out) { _ in }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let document = try decoder.decode(JSONExport.self, from: Data(contentsOf: result.folder.appendingPathComponent("Dayleaf.json")))
        #expect(document.entries.count == 1)
        #expect(document.entries[0].journal == "Personal")
        #expect(document.entries[0].text.contains("![A leaf](attachments/"))
        let file = result.folder.appendingPathComponent(document.entries[0].attachments[0].path)
        #expect(try Data(contentsOf: file) == Data([1, 2, 3]))
    }
}
