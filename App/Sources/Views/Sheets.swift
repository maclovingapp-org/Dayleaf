import DayleafCore
import SwiftUI

/// Earlier versions of the open entry, with a preview and Restore.
struct VersionHistorySheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var versions: [HistoryVersion] = []
    @State private var selected: HistoryVersion?
    @State private var preview: Entry?
    @State private var loaded = false

    var body: some View {
        SheetCard(title: "Version history", width: 680) {
            if !loaded {
                Text("Loading…").type(.ui).foregroundStyle(Color.ink2).frame(height: 300)
            } else if versions.isEmpty {
                Text("No earlier versions yet. Dayleaf keeps one every few minutes while you write, up to 30 per entry.")
                    .type(.ui).foregroundStyle(Color.ink2).frame(height: 120, alignment: .top)
            } else {
                HStack(alignment: .top, spacing: DS.Space.l) {
                    ScrollView {
                        VStack(spacing: 2) {
                            ForEach(versions) { version in
                                Button {
                                    select(version)
                                } label: {
                                    Text(version.savedAt.formatted(date: .abbreviated, time: .shortened))
                                        .type(.ui).foregroundStyle(Color.ink)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .padding(.horizontal, DS.Space.s)
                                        .frame(height: DS.Size.row)
                                }
                                .buttonStyle(RowButtonStyle(isSelected: selected == version))
                            }
                        }
                    }
                    .frame(width: 200, height: 340)
                    ScrollView {
                        Text(preview.map { MarkdownText.plainText(of: $0.body) } ?? "")
                            .type(.readingSmall)
                            .foregroundStyle(Color.ink)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(DS.Space.m)
                    }
                    .frame(height: 340)
                    .background(Color.well, in: RoundedRectangle(cornerRadius: DS.Radius.card))
                }
            }
            HStack {
                Spacer()
                Button("Close") { dismiss() }
                    .buttonStyle(.bordered)
                    .keyboardShortcut(.cancelAction)
                Button("Restore This Version") {
                    guard let preview, let document = model.document else { return }
                    document.entry.tags = preview.tags
                    document.entry.starred = preview.starred
                    document.entry.attachments = Array(Set(document.entry.attachments).union(preview.attachments))
                    document.replaceBody(preview.body)
                    model.notice = "Restored. The text you replaced is kept in the history too."
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(preview == nil)
            }
        }
        .task {
            guard let library = model.library, let document = model.document else { loaded = true; return }
            await document.saveNow()
            versions = await library.historyVersions(for: document.entry.id)
            loaded = true
            if let first = versions.first { select(first) }
        }
    }

    private func select(_ version: HistoryVersion) {
        selected = version
        guard let library = model.library, let id = model.document?.entry.id else { return }
        Task { preview = try? await library.loadHistoryVersion(version, of: id) }
    }
}

/// Print or save as PDF a range of days.
struct PrintRangeSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var from = DayKey.today.adding(days: -6)
    @State private var to = DayKey.today
    @State private var choosing: Int?
    var asPDF = false

    var body: some View {
        let count = model.filteredSummaries.filter { $0.day >= from && $0.day <= to }.count
        SheetCard(title: asPDF ? "Export a date range as PDF" : "Print a date range", width: 440) {
            HStack(spacing: DS.Space.m) {
                dayButton("From", day: from, tag: 0)
                dayButton("To", day: to, tag: 1)
            }
            Text(rangeNote(count)).type(.small).foregroundStyle(Color.ink2)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .buttonStyle(.bordered)
                    .keyboardShortcut(.cancelAction)
                Button(asPDF ? "Export PDF…" : "Print…") {
                    let ids = model.filteredSummaries.filter { $0.day >= from && $0.day <= to }.map(\.id)
                    dismiss()
                    Task { await PrintController.printRange(ids: ids, model: model, asPDF: asPDF) }
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(count == 0)
            }
        }
    }

    private func rangeNote(_ count: Int) -> String {
        let journal = model.journal(model.journalFilter)?.name
        let scope = journal.map { " in \($0)" } ?? ""
        return count == 0 ? "No entries\(scope) in these days." : (count == 1 ? "1 entry\(scope)." : "\(count) entries\(scope).")
    }

    private func dayButton(_ label: String, day: DayKey, tag: Int) -> some View {
        VStack(alignment: .leading, spacing: DS.Space.xs) {
            Text(label).type(.small).foregroundStyle(Color.ink2)
            Button {
                choosing = tag
            } label: {
                Text(day.date().formatted(date: .abbreviated, time: .omitted))
                    .type(.ui).foregroundStyle(Color.ink)
                    .padding(.horizontal, DS.Space.m)
                    .frame(minWidth: 150, minHeight: DS.Size.controlHeight, alignment: .leading)
                    .background(Color.well, in: RoundedRectangle(cornerRadius: DS.Radius.control))
                    .overlay(RoundedRectangle(cornerRadius: DS.Radius.control).strokeBorder(Color.controlEdge))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(label), \(DayFormat.long(day))")
            .popover(isPresented: Binding(get: { choosing == tag }, set: { if !$0 { choosing = nil } })) {
                DayPicker(selection: day) { picked in
                    if tag == 0 { from = picked; if to < picked { to = picked } } else { to = picked; if from > picked { from = picked } }
                    choosing = nil
                }
            }
        }
    }
}

/// Entries deleted in the last 30 days, with Restore.
struct RecentlyDeletedSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var items: [(entry: Entry, deletedAt: Date)] = []
    @State private var loaded = false

    var body: some View {
        SheetCard(title: "Recently deleted", width: 520) {
            if !loaded {
                Text("Loading…").type(.ui).foregroundStyle(Color.ink2)
            } else if items.isEmpty {
                Text("Nothing here. Deleted entries stay for 30 days before they’re removed for good.")
                    .type(.ui).foregroundStyle(Color.ink2)
            } else {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(items, id: \.entry.id) { item in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.entry.title.isEmpty ? "Untitled" : item.entry.title).type(.readingTitle).foregroundStyle(Color.ink)
                                    Text("\(DayFormat.long(item.entry.day)) · deleted \(item.deletedAt.formatted(date: .abbreviated, time: .omitted))")
                                        .type(.caption).foregroundStyle(Color.ink2)
                                }
                                Spacer()
                                Button("Restore") {
                                    Task {
                                        await model.restoreDeleted(item.entry.id)
                                        items.removeAll { $0.entry.id == item.entry.id }
                                    }
                                }
                                .buttonStyle(.bordered)
                            }
                            .padding(.vertical, DS.Space.s)
                            Hairline()
                        }
                    }
                }
                .frame(maxHeight: 320)
            }
            HStack {
                Spacer()
                Button("Done") { dismiss() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .task {
            items = (try? await model.library?.deletedEntries()) ?? []
            loaded = true
        }
    }
}
