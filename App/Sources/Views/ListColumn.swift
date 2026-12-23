import DayleafCore
import SwiftUI

/// The middle column: what the current place lists.
struct ListColumn: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            switch model.place {
            case .calendar:
                MonthGrid()
                    .padding(.horizontal, DS.Space.l)
                    .padding(.top, DS.Space.m)
                    .padding(.bottom, DS.Space.m)
                Hairline()
                DayList(day: model.selectedDay)
            case .today:
                DayList(day: .today)
            case .search:
                SearchControls()
                Hairline()
                GroupedEntryList(summaries: model.searchResults, terms: model.query.terms,
                                 empty: model.query.isEmpty ? "Type to search every entry, or choose a filter."
                                     : "Nothing matches. Try fewer words or clear a filter.")
            case .onThisDay:
                OnThisDayList()
            case .starred:
                GroupedEntryList(summaries: model.filteredSummaries.filter(\.starred), terms: [],
                                 empty: "Star the entries that matter, and they’ll gather here. Choose Entry › Star or press ⌘D.")
            case .timeline:
                GroupedEntryList(summaries: model.filteredSummaries, terms: [],
                                 empty: "Your entries will appear here, newest first.")
            case .year:
                EmptyView()
            }
        }
        .background(Color.page)
    }
}

/// Entries on one day, with a button for another entry that day.
struct DayList: View {
    @Environment(AppModel.self) private var model
    let day: DayKey

    var body: some View {
        let entries = model.entries(on: day)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: DS.Space.xs) {
                Text(DayFormat.long(day)).type(.readingTitle).foregroundStyle(Color.ink2)
                    .padding(.horizontal, DS.Space.s)
                    .padding(.top, DS.Space.m)
                    .padding(.bottom, DS.Space.xs)
                if entries.isEmpty {
                    Text(day == .today ? "Nothing yet today. The page is ready." : "Nothing written on this day.")
                        .type(.ui).foregroundStyle(Color.ink2)
                        .padding(.horizontal, DS.Space.s)
                }
                ForEach(entries) { summary in
                    EntryRow(summary: summary, terms: [], showDate: false)
                }
                if !entries.isEmpty {
                    Button {
                        model.newDraft(on: day)
                    } label: {
                        HStack(spacing: DS.Space.s) {
                            Glyph(.plus, size: 14, color: .leafText)
                            Text("Another Entry This Day").type(.ui).foregroundStyle(Color.leafText)
                            Spacer()
                        }
                        .padding(.horizontal, DS.Space.s)
                        .frame(height: DS.Size.row)
                    }
                    .buttonStyle(RowButtonStyle())
                }
            }
            .padding(.horizontal, DS.Space.s)
            .padding(.bottom, DS.Space.l)
        }
    }
}

/// A long list grouped by day, lazily built so ten thousand entries scroll smoothly.
struct GroupedEntryList: View {
    @Environment(AppModel.self) private var model
    let summaries: [EntrySummary]
    let terms: [String]
    let empty: String

    var body: some View {
        if summaries.isEmpty {
            VStack(alignment: .leading) {
                Text(empty).type(.ui).foregroundStyle(Color.ink2).fixedSize(horizontal: false, vertical: true)
                Spacer()
            }
            .padding(DS.Space.l)
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: DS.Space.xs, pinnedViews: [.sectionHeaders]) {
                        ForEach(groups, id: \.day) { group in
                            Section {
                                ForEach(group.entries) { summary in
                                    EntryRow(summary: summary, terms: terms, showDate: false).id(summary.id)
                                }
                            } header: {
                                Text(DayFormat.long(group.day))
                                    .type(.small)
                                    .foregroundStyle(Color.ink2)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.horizontal, DS.Space.s)
                                    .padding(.vertical, DS.Space.xs + 2)
                                    .background(Color.page)
                                    .accessibilityAddTraits(.isHeader)
                            }
                        }
                    }
                    .padding(.horizontal, DS.Space.s)
                    .padding(.bottom, DS.Space.l)
                }
                .onChange(of: model.selectedEntryID) { _, id in
                    if let id { withAnimation(nil) { proxy.scrollTo(id) } }
                }
            }
        }
    }

    private var groups: [(day: DayKey, entries: [EntrySummary])] {
        var result: [(day: DayKey, entries: [EntrySummary])] = []
        for summary in summaries {
            if result.last?.day == summary.day {
                result[result.count - 1].entries.append(summary)
            } else {
                result.append((summary.day, [summary]))
            }
        }
        return result
    }
}

/// "On this day" from earlier years, grouped by how long ago.
struct OnThisDayList: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let today = DayKey.today
        let years = WritingDays.onThisDay(today, in: model.filteredSummaries)
        if years.isEmpty {
            VStack(alignment: .leading, spacing: DS.Space.s) {
                Text("Nothing from \(DayFormat.monthDay(today)) in earlier years yet.").type(.uiStrong).foregroundStyle(Color.ink)
                Text("What you write today will be here next year.").type(.ui).foregroundStyle(Color.ink2)
                Spacer()
            }
            .padding(DS.Space.l)
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: DS.Space.xs) {
                    ForEach(years, id: \.year) { group in
                        let ago = today.year - group.year
                        Text(ago == 1 ? "A year ago, \(String(group.year))" : "\(ago) years ago, \(String(group.year))")
                            .type(.readingTitle).foregroundStyle(Color.ink2)
                            .padding(.horizontal, DS.Space.s)
                            .padding(.top, DS.Space.m)
                            .accessibilityAddTraits(.isHeader)
                        ForEach(group.entries) { EntryRow(summary: $0, terms: [], showDate: false) }
                    }
                }
                .padding(.horizontal, DS.Space.s)
                .padding(.bottom, DS.Space.l)
            }
        }
    }
}

/// One entry in a list: title, snippet, time, journal, star and photos.
struct EntryRow: View {
    @Environment(AppModel.self) private var model
    let summary: EntrySummary
    let terms: [String]
    var showDate: Bool

    var body: some View {
        let selected = model.selectedEntryID == summary.id
        Button {
            model.open(summary.id)
            if model.place == .calendar || model.place == .today { model.selectedDay = summary.day }
        } label: {
            HStack(alignment: .top, spacing: 0) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(highlighted(summary.title.isEmpty ? "Untitled" : summary.title))
                        .type(.readingTitle)
                        .foregroundStyle(summary.title.isEmpty ? Color.ink2 : Color.ink)
                        .lineLimit(1)
                    if !summary.snippet.isEmpty {
                        Text(highlighted(summary.snippet))
                            .type(.readingSmall)
                            .foregroundStyle(Color.ink2)
                            .lineLimit(2)
                    }
                    HStack(spacing: DS.Space.s) {
                        if let journal = model.journal(summary.journalID) {
                            Circle().fill(Color.journal(journal.color)).frame(width: 7, height: 7)
                            Text(journal.name).type(.caption).foregroundStyle(Color.ink2)
                        }
                        Text(DayFormat.time(summary.createdAt)).type(.caption).foregroundStyle(Color.ink2)
                        if summary.photoCount > 0 {
                            HStack(spacing: 2) {
                                Glyph(.photo, size: 12, color: .ink2)
                                if summary.photoCount > 1 { Text("\(summary.photoCount)").type(.caption).foregroundStyle(Color.ink2) }
                            }
                        }
                        if !summary.tags.isEmpty {
                            Text(summary.tags.prefix(2).map { "#\($0)" }.joined(separator: " "))
                                .type(.caption).foregroundStyle(Color.ink2).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                        if summary.starred { Glyph(.starFilled, size: 12, color: .star) }
                    }
                }
                .padding(.leading, DS.Space.s)
                .padding(.trailing, DS.Space.s)
                .padding(.vertical, DS.Space.s)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(RowButtonStyle(isSelected: selected))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }

    private var accessibilityText: String {
        var parts = [summary.title.isEmpty ? "Untitled entry" : summary.title, DayFormat.long(summary.day), DayFormat.time(summary.createdAt)]
        if let journal = model.journal(summary.journalID) { parts.append(journal.name) }
        if summary.starred { parts.append("starred") }
        if summary.photoCount > 0 { parts.append(summary.photoCount == 1 ? "1 photo" : "\(summary.photoCount) photos") }
        return parts.joined(separator: ", ")
    }

    private func highlighted(_ text: String) -> AttributedString {
        var result = AttributedString(text)
        for range in SearchHighlight.ranges(of: terms, in: text) {
            if let lower = AttributedString.Index(range.lowerBound, within: result),
               let upper = AttributedString.Index(range.upperBound, within: result) {
                result[lower..<upper].backgroundColor = .highlight
                // The find highlight is light in both appearances, so its text is always dark.
                result[lower..<upper].foregroundColor = .black
            }
        }
        return result
    }
}

enum DayFormat {
    static func long(_ day: DayKey) -> String {
        let date = day.date()
        let today = DayKey.today
        if day == today { return "Today, " + date.formatted(.dateTime.day().month(.wide)) }
        if day == today.adding(days: -1) { return "Yesterday, " + date.formatted(.dateTime.day().month(.wide)) }
        if day.year == today.year { return date.formatted(.dateTime.weekday(.wide).day().month(.wide)) }
        return date.formatted(.dateTime.weekday(.wide).day().month(.wide).year())
    }

    static func page(_ day: DayKey) -> String {
        day.date().formatted(.dateTime.weekday(.wide).day().month(.wide).year())
    }

    static func pageShort(_ day: DayKey) -> String {
        day.date().formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).year())
    }

    static func pageShortest(_ day: DayKey) -> String {
        day.date().formatted(.dateTime.day().month(.abbreviated).year())
    }

    static func monthDay(_ day: DayKey) -> String {
        day.date().formatted(.dateTime.day().month(.wide))
    }

    static func time(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .shortened)
    }

    static func month(_ day: DayKey) -> String {
        day.date().formatted(.dateTime.month(.wide).year())
    }
}
