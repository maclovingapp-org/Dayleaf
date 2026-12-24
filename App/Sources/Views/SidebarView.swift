import DayleafCore
import SwiftUI

/// The sidebar: places and journals on the window material, always visible, with a gentle count of days
/// written this month pinned at the bottom.
struct SidebarView: View {
    @Environment(AppModel.self) private var model
    @State private var addingJournal = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(Place.allCases) { place in
                    PlaceRow(place: place)
                }
                SidebarHeading("Journals")
                JournalRow(journal: nil)
                ForEach(model.contents.journals) { journal in
                    JournalRow(journal: journal)
                }
                Button {
                    addingJournal = true
                } label: {
                    SidebarRowLabel(title: "Add Journal", glyph: .plus)
                }
                .buttonStyle(RowButtonStyle())
                .help("Add a journal")
            }
            .padding(.horizontal, 12)
            .padding(.top, DS.Size.trafficLights)
            .padding(.bottom, DS.Space.m)
        }
        .scrollIndicators(.never)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            DaysWrittenNote()
                .padding(.horizontal, 20)
                .padding(.vertical, DS.Space.m)
        }
        .sheet(isPresented: $addingJournal) { JournalEditorSheet(journal: nil) }
    }
}

private struct PlaceRow: View {
    @Environment(AppModel.self) private var model
    let place: Place

    var count: Int? {
        switch place {
        case .starred: model.filteredSummaries.filter(\.starred).count
        case .onThisDay: WritingDays.onThisDay(.today, in: model.filteredSummaries).reduce(0) { $0 + $1.entries.count }
        default: nil
        }
    }

    var body: some View {
        let selected = model.place == place
        Button {
            model.go(to: place)
        } label: {
            SidebarRowLabel(title: place.title, glyph: place.glyph, isSelected: selected,
                            count: (count ?? 0) > 0 ? count : nil)
        }
        .buttonStyle(RowButtonStyle(isSelected: selected))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityValue(count.map { "\($0)" } ?? "")
    }
}

private struct JournalRow: View {
    @Environment(AppModel.self) private var model
    let journal: Journal?
    @State private var editing = false
    @State private var confirmDelete = false

    var body: some View {
        let selected = model.journalFilter == journal?.id
        Button {
            model.journalFilter = journal?.id
            if model.place == .search { model.refreshSearch() }
        } label: {
            SidebarRowLabel(title: journal?.name ?? "All Journals", glyph: journal == nil ? .journal : .leaf,
                            glyphColor: journal.map { Color.journal($0.color) }, isSelected: selected, count: count)
        }
        .buttonStyle(RowButtonStyle(isSelected: selected))
        .accessibilityLabel(journal?.name ?? "All Journals")
        .accessibilityValue("\(count) entries")
        .accessibilityAddTraits(selected ? .isSelected : [])
        .contextMenu {
            if let journal {
                Button("Edit Journal…") { editing = true }
                Button("Make Default Journal") {
                    model.contents.defaultJournalID = journal.id
                    model.saveContents()
                }
                .disabled(model.contents.defaultJournalID == journal.id)
                Divider()
                Button("Delete Journal…") { confirmDelete = true }
                    .disabled(model.contents.journals.count < 2)
            }
        }
        .sheet(isPresented: $editing) { JournalEditorSheet(journal: journal) }
        .sheet(isPresented: $confirmDelete) {
            if let journal { DeleteJournalSheet(journal: journal) }
        }
    }

    var count: Int {
        guard let journal else { return model.summaries.count }
        return model.summaries.lazy.filter { $0.journalID == journal.id }.count
    }
}

/// A quiet count of days written this month. Never a streak, never a nudge.
struct DaysWrittenNote: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let today = DayKey.today
        let days = model.writtenDays.filter { $0.year == today.year && $0.month == today.month }.count
        let month = Calendar.journal.monthSymbols[today.month - 1]
        HStack(alignment: .firstTextBaseline, spacing: DS.Space.s) {
            Image(systemName: "leaf").font(.system(size: 11)).foregroundStyle(Color.leaf)
            Text(days == 0 ? "No pages yet in \(month)." : (days == 1 ? "You wrote on 1 day in \(month)." : "You wrote on \(days) days in \(month)."))
                .type(.small)
                .foregroundStyle(Color.ink2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

struct JournalEditorSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let journal: Journal?
    @State private var name = ""
    @State private var color: JournalColor = .leaf
    @FocusState private var nameFocused: Bool

    var body: some View {
        SheetCard(title: journal == nil ? "New journal" : "Edit journal", width: 380) {
            VStack(alignment: .leading, spacing: DS.Space.s) {
                Text("Name").type(.small).foregroundStyle(Color.ink2)
                TextField("Personal, Work, Travel…", text: $name, prompt: Text("Personal, Work, Travel…").foregroundStyle(Color.ink3))
                    .focused($nameFocused)
                    .fieldChrome(focused: nameFocused)
                    .onSubmit(save)
            }
            VStack(alignment: .leading, spacing: DS.Space.s) {
                Text("Colour").type(.small).foregroundStyle(Color.ink2)
                HStack(spacing: DS.Space.m) {
                    ForEach(JournalColor.allCases, id: \.self) { option in
                        Button {
                            color = option
                        } label: {
                            Circle().fill(Color.journal(option))
                                .frame(width: 22, height: 22)
                                .overlay(Circle().strokeBorder(Color.page, lineWidth: 2).padding(2).opacity(color == option ? 1 : 0))
                                .overlay(Circle().strokeBorder(Color.journal(option), lineWidth: 2).padding(-3).opacity(color == option ? 1 : 0))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(option.displayName)
                        .accessibilityAddTraits(color == option ? .isSelected : [])
                    }
                }
            }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .buttonStyle(.bordered)
                    .keyboardShortcut(.cancelAction)
                Button(journal == nil ? "Add Journal" : "Save", action: save)
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .onAppear {
            name = journal?.name ?? ""
            color = journal?.color ?? JournalColor.allCases[model.contents.journals.count % JournalColor.allCases.count]
            nameFocused = true
        }
    }

    private func save() {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        if var journal {
            journal.name = trimmed
            journal.color = color
            model.updateJournal(journal)
        } else {
            let added = model.addJournal(name: trimmed, color: color)
            model.journalFilter = added.id
        }
        dismiss()
    }
}

struct DeleteJournalSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let journal: Journal
    @State private var target: UUID?

    var body: some View {
        let others = model.contents.journals.filter { $0.id != journal.id }
        SheetCard(title: "Delete “\(journal.name)”?", width: 420) {
            Text("Its entries are kept and move to the journal you choose.")
                .type(.ui).foregroundStyle(Color.ink2)
            Picker("Move entries to", selection: Binding(get: { target ?? others.first?.id }, set: { target = $0 })) {
                ForEach(others) { Text($0.name).tag(Optional($0.id)) }
            }
            .type(.ui)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .buttonStyle(.bordered)
                    .keyboardShortcut(.cancelAction)
                Button("Delete Journal") {
                    guard let destination = target ?? others.first?.id else { return }
                    Task { await model.deleteJournal(journal.id, moveTo: destination) }
                    dismiss()
                }
                .buttonStyle(.borderedProminent).tint(.red)
            }
        }
    }
}
