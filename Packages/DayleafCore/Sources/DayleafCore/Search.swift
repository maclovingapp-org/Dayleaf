import Foundation

/// Turns text into folded search terms: lowercase, without accents, split into words (CJK included).
public enum SearchTerms {
    public static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
    }

    public static func words(in text: String) -> [String] {
        let folded = fold(text)
        var words: [String] = []
        folded.enumerateSubstrings(in: folded.startIndex..<folded.endIndex, options: [.byWords, .localized]) { word, _, _, _ in
            if let word, !word.isEmpty { words.append(word) }
        }
        return words
    }

    /// Unique terms for an entry: its plain text, tags and attachment file names.
    public static func terms(for entry: Entry) -> String {
        var set = Set<String>()
        var ordered: [String] = []
        func add(_ text: String) {
            for word in words(in: text) where set.insert(word).inserted { ordered.append(word) }
        }
        add(MarkdownText.plainText(of: entry.body))
        for tag in entry.tags { add(tag) }
        for attachment in entry.attachments { add(attachment.filename) }
        return ordered.joined(separator: " ")
    }
}

/// What to look for. Empty text with no filters matches everything.
public struct SearchQuery: Equatable, Sendable {
    public var text: String
    public var tags: Set<String>
    public var from: DayKey?
    public var to: DayKey?
    public var starredOnly: Bool
    public var photosOnly: Bool
    public var journalIDs: Set<UUID>

    public init(text: String = "", tags: Set<String> = [], from: DayKey? = nil, to: DayKey? = nil,
                starredOnly: Bool = false, photosOnly: Bool = false, journalIDs: Set<UUID> = []) {
        self.text = text
        self.tags = tags
        self.from = from
        self.to = to
        self.starredOnly = starredOnly
        self.photosOnly = photosOnly
        self.journalIDs = journalIDs
    }

    public var hasFilters: Bool {
        !tags.isEmpty || from != nil || to != nil || starredOnly || photosOnly || !journalIDs.isEmpty
    }

    public var isEmpty: Bool { text.trimmingCharacters(in: .whitespaces).isEmpty && !hasFilters }

    /// The folded words of the text, each matched as a word prefix.
    public var terms: [String] { SearchTerms.words(in: text) }
}

/// An in-memory inverted index over every entry: a sorted vocabulary with posting lists, so each query word is
/// a binary search for its prefix range and a merge of postings. Built off the main thread.
public struct SearchIndex: Sendable {
    public private(set) var summaries: [EntrySummary]
    private var vocabulary: [String] = []
    private var postings: [[Int32]] = []
    private var ordinals: [UUID: Int] = [:]

    public init(_ items: [IndexedEntry]) {
        summaries = items.map(\.summary)
        var map: [String: [Int32]] = [:]
        map.reserveCapacity(items.count * 8)
        for (ordinal, item) in items.enumerated() {
            ordinals[item.summary.id] = ordinal
            for term in item.terms.split(separator: " ") {
                map[String(term), default: []].append(Int32(ordinal))
            }
        }
        vocabulary = map.keys.sorted()
        postings = vocabulary.map { map[$0]! }
    }

    public var count: Int { summaries.count }

    /// Entry summaries matching the query, newest first.
    public func search(_ query: SearchQuery) -> [EntrySummary] {
        let terms = query.terms
        var candidates: [Int]?
        for term in terms {
            let matches = ordinalsMatching(prefix: term)
            if let current = candidates {
                let set = Set(matches)
                candidates = current.filter { set.contains($0) }
            } else {
                candidates = matches.sorted()
            }
            if candidates?.isEmpty == true { break }
        }
        let foldedTags = Set(query.tags.map { $0.lowercased() })
        let pool: [Int] = candidates ?? Array(summaries.indices)
        var result: [EntrySummary] = []
        result.reserveCapacity(min(pool.count, 2000))
        for ordinal in pool {
            let s = summaries[ordinal]
            if query.starredOnly, !s.starred { continue }
            if query.photosOnly, s.photoCount == 0 { continue }
            if !query.journalIDs.isEmpty, !query.journalIDs.contains(s.journalID) { continue }
            if let from = query.from, s.day < from { continue }
            if let to = query.to, s.day > to { continue }
            if !foldedTags.isEmpty, !s.tags.contains(where: { foldedTags.contains($0.lowercased()) }) { continue }
            result.append(s)
        }
        result.sort(by: EntrySummary.newestFirst)
        return result
    }

    private func ordinalsMatching(prefix: String) -> [Int] {
        var low = 0
        var high = vocabulary.count
        while low < high {
            let mid = (low + high) / 2
            if vocabulary[mid] < prefix { low = mid + 1 } else { high = mid }
        }
        var seen = Set<Int32>()
        var i = low
        while i < vocabulary.count, vocabulary[i].hasPrefix(prefix) {
            for ordinal in postings[i] { seen.insert(ordinal) }
            i += 1
        }
        return seen.map(Int.init)
    }

    /// Every tag in use, with how many entries carry it, most used first.
    public func tagCounts() -> [(tag: String, count: Int)] {
        var counts: [String: (String, Int)] = [:]
        for s in summaries {
            for tag in s.tags {
                let key = tag.lowercased()
                counts[key] = (counts[key]?.0 ?? tag, (counts[key]?.1 ?? 0) + 1)
            }
        }
        return counts.values.map { (tag: $0.0, count: $0.1) }
            .sorted { $0.count != $1.count ? $0.count > $1.count : $0.tag.localizedCaseInsensitiveCompare($1.tag) == .orderedAscending }
    }
}

/// Where the query words occur in a piece of text, for highlighting results.
public enum SearchHighlight {
    public static func ranges(of terms: [String], in text: String) -> [Range<String.Index>] {
        guard !terms.isEmpty else { return [] }
        var ranges: [Range<String.Index>] = []
        text.enumerateSubstrings(in: text.startIndex..<text.endIndex, options: [.byWords, .localized]) { word, range, _, _ in
            guard let word else { return }
            let folded = SearchTerms.fold(word)
            for term in terms where folded.hasPrefix(term) {
                // Highlight the matched prefix only.
                let length = min(term.count, word.count)
                let end = text.index(range.lowerBound, offsetBy: length, limitedBy: range.upperBound) ?? range.upperBound
                ranges.append(range.lowerBound..<end)
                break
            }
        }
        return ranges
    }
}

/// Days written: a gentle count, never a streak.
public enum WritingDays {
    public static func days(in summaries: [EntrySummary]) -> Set<DayKey> {
        Set(summaries.map(\.day))
    }

    public static func count(in summaries: [EntrySummary], year: Int, month: Int) -> Int {
        days(in: summaries).filter { $0.year == year && $0.month == month }.count
    }

    /// Earlier-year entries on the same month and day, grouped by year, most recent year first.
    public static func onThisDay(_ day: DayKey, in summaries: [EntrySummary]) -> [(year: Int, entries: [EntrySummary])] {
        let matching = summaries.filter { $0.day.isSameMonthDay(as: day) && $0.day.year < day.year }
        let grouped = Dictionary(grouping: matching, by: \.day.year)
        return grouped.keys.sorted(by: >).map { year in
            (year, grouped[year]!.sorted(by: EntrySummary.newestFirst))
        }
    }
}
