import Foundation

extension Calendar {
    /// The calendar days are counted in: Gregorian whatever calendar the Mac is set to, with the person's
    /// time zone, language and first day of the week. A day is stored as year, month and day, so it has to
    /// mean the same thing when that setting changes, in an export and in an import.
    public static var journal: Calendar {
        let current = Calendar.current
        guard current.identifier != .gregorian else { return current }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = current.timeZone
        calendar.locale = current.locale
        calendar.firstWeekday = current.firstWeekday
        return calendar
    }
}

/// A calendar day, independent of time zone: the day an entry belongs to.
public struct DayKey: Hashable, Comparable, Sendable, CustomStringConvertible {
    public var year: Int
    public var month: Int
    public var day: Int

    public init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    public init(date: Date, calendar: Calendar = .journal) {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        self.init(year: parts.year ?? 2000, month: parts.month ?? 1, day: parts.day ?? 1)
    }

    /// Parses "yyyy-MM-dd".
    public init?(string: some StringProtocol) {
        let parts = string.split(separator: "-")
        guard parts.count == 3, let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]),
              (1...12).contains(m), (1...31).contains(d) else { return nil }
        self.init(year: y, month: m, day: d)
    }

    public static var today: DayKey { DayKey(date: Date()) }

    public var description: String {
        String(format: "%04d-%02d-%02d", year, month, day)
    }

    /// Midday on this day in `calendar`'s time zone (midday avoids daylight-saving edges).
    public func date(calendar: Calendar = .journal) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12)) ?? Date()
    }

    public func adding(days: Int, calendar: Calendar = .journal) -> DayKey {
        let moved = calendar.date(byAdding: .day, value: days, to: date(calendar: calendar)) ?? date(calendar: calendar)
        return DayKey(date: moved, calendar: calendar)
    }

    public static func < (lhs: DayKey, rhs: DayKey) -> Bool {
        (lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day)
    }

    /// Versions up to 1.0 counted days in the Mac's own calendar, so with the Buddhist one an entry of 2026 was
    /// stored under 2569. Such a day is far from the date the entry was started; this returns the same day in the
    /// Gregorian calendar. Every other day is returned unchanged.
    func inJournalCalendar(createdAt: Date) -> DayKey {
        func distance(_ calendar: Calendar) -> Int { abs(calendar.component(.year, from: createdAt) - year) }
        guard distance(.journal) > 60 else { return self }
        let others: [Calendar.Identifier] = [.buddhist, .japanese, .republicOfChina, .persian, .indian, .hebrew,
                                             .islamicUmmAlQura, .islamicCivil, .islamic, .islamicTabular, .coptic,
                                             .ethiopicAmeteMihret, .ethiopicAmeteAlem]
        let calendars = others.map { identifier in
            var calendar = Calendar(identifier: identifier)
            calendar.timeZone = Calendar.journal.timeZone
            return calendar
        }
        // The Mac's own calendar first, when several are equally near.
        let own = calendars.filter { $0.identifier == Calendar.current.identifier }
        guard let nearest = (own + calendars).min(by: { distance($0) < distance($1) }), distance(nearest) <= 60,
              let date = nearest.date(from: DateComponents(era: nearest.component(.era, from: createdAt), year: year,
                                                           month: month, day: day, hour: 12)) else { return self }
        return DayKey(date: date)
    }

    /// Whether this is the same month and day as `other` in an earlier year ("On this day").
    public func isSameMonthDay(as other: DayKey) -> Bool {
        month == other.month && day == other.day
    }
}

extension DayKey: Codable {
    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let text = try container.decode(String.self)
        guard let key = DayKey(string: text) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Not a day: \(text)")
        }
        self = key
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(description)
    }
}

/// The colours a journal can have. The interface maps each to its light and dark tones.
public enum JournalColor: String, Codable, CaseIterable, Sendable {
    case leaf, river, clay, plum, ochre, slate

    public var displayName: String {
        switch self {
        case .leaf: "Leaf"
        case .river: "River"
        case .clay: "Clay"
        case .plum: "Plum"
        case .ochre: "Ochre"
        case .slate: "Slate"
        }
    }
}

public struct Journal: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var color: JournalColor
    public var createdAt: Date

    public init(id: UUID = UUID(), name: String, color: JournalColor, createdAt: Date = Date()) {
        self.id = id
        self.name = name
        self.color = color
        self.createdAt = createdAt
    }
}

/// A template offered when an entry is empty. The body is Markdown.
public struct EntryTemplate: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var body: String

    public init(id: UUID = UUID(), name: String, body: String) {
        self.id = id
        self.name = name
        self.body = body
    }
}

/// What kind of file an attachment is.
public enum AttachmentKind: String, Codable, Sendable {
    case image
    case file
}

/// A photo or file stored with an entry. The bytes live in their own encrypted file; the caption lives in the
/// entry's Markdown (`![caption](attachment:<id>)`).
public struct AttachmentInfo: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var filename: String
    public var kind: AttachmentKind
    public var byteCount: Int
    public var pixelWidth: Int?
    public var pixelHeight: Int?

    public init(id: UUID = UUID(), filename: String, kind: AttachmentKind, byteCount: Int,
                pixelWidth: Int? = nil, pixelHeight: Int? = nil) {
        self.id = id
        self.filename = filename
        self.kind = kind
        self.byteCount = byteCount
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
    }
}

/// One journal entry. The body is Markdown, the stored form.
public struct Entry: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var journalID: UUID
    public var day: DayKey
    public var createdAt: Date
    public var modifiedAt: Date
    public var body: String
    public var tags: [String]
    public var starred: Bool
    public var attachments: [AttachmentInfo]

    public init(id: UUID = UUID(), journalID: UUID, day: DayKey, createdAt: Date = Date(), modifiedAt: Date = Date(),
                body: String = "", tags: [String] = [], starred: Bool = false, attachments: [AttachmentInfo] = []) {
        self.id = id
        self.journalID = journalID
        self.day = day
        self.createdAt = createdAt
        self.modifiedAt = modifiedAt
        self.body = body
        self.tags = tags
        self.starred = starred
        self.attachments = attachments
    }

    public var title: String { MarkdownText.title(of: body) }
    public var isEmpty: Bool { body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && attachments.isEmpty }
    public var photoCount: Int { attachments.filter { $0.kind == .image }.count }

    /// Attachments that the body still refers to, in the order they appear.
    public var referencedAttachments: [AttachmentInfo] {
        let ids = AttachmentMarkup.references(in: body).map(\.id)
        let byID = Dictionary(attachments.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return ids.compactMap { byID[$0] }
    }
}

/// What lists, the calendar and search need to know about an entry without decrypting it.
public struct EntrySummary: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var journalID: UUID
    public var day: DayKey
    public var createdAt: Date
    public var modifiedAt: Date
    public var title: String
    public var snippet: String
    public var tags: [String]
    public var starred: Bool
    public var photoCount: Int
    public var fileCount: Int
    public var wordCount: Int

    public init(entry: Entry) {
        id = entry.id
        journalID = entry.journalID
        day = entry.day
        createdAt = entry.createdAt
        modifiedAt = entry.modifiedAt
        title = MarkdownText.title(of: entry.body)
        snippet = MarkdownText.snippet(of: entry.body, skippingTitle: true)
        tags = entry.tags
        starred = entry.starred
        photoCount = entry.attachments.filter { $0.kind == .image }.count
        fileCount = entry.attachments.filter { $0.kind == .file }.count
        wordCount = MarkdownText.wordCount(of: entry.body)
    }

    public var hasPhotos: Bool { photoCount > 0 }

    /// Newest first: by day, then by the time the entry was started.
    public static func newestFirst(_ a: EntrySummary, _ b: EntrySummary) -> Bool {
        if a.day != b.day { return a.day > b.day }
        return a.createdAt > b.createdAt
    }
}

/// The encrypted settings that belong to the journal itself: journals, templates and prompts.
public struct LibraryContents: Codable, Sendable, Equatable {
    public var journals: [Journal]
    public var templates: [EntryTemplate]
    public var prompts: [String]
    public var defaultJournalID: UUID?

    public init(journals: [Journal], templates: [EntryTemplate], prompts: [String], defaultJournalID: UUID?) {
        self.journals = journals
        self.templates = templates
        self.prompts = prompts
        self.defaultJournalID = defaultJournalID
    }

    public static func starter() -> LibraryContents {
        let personal = Journal(name: "Personal", color: .leaf)
        return LibraryContents(
            journals: [personal],
            templates: StarterContent.templates,
            prompts: StarterContent.prompts,
            defaultJournalID: personal.id
        )
    }

    public var defaultJournal: Journal? {
        journals.first { $0.id == defaultJournalID } ?? journals.first
    }
}

/// Tags are compared without case and stored as typed, trimmed and without a leading '#'.
public enum Tags {
    public static func normalize(_ raw: String) -> String {
        var tag = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while tag.hasPrefix("#") { tag.removeFirst() }
        return tag.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func merge(_ tags: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for raw in tags {
            let tag = normalize(raw)
            guard !tag.isEmpty, seen.insert(tag.lowercased()).inserted else { continue }
            result.append(tag)
        }
        return result
    }
}
