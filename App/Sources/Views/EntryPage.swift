import DayleafCore
import SwiftUI

/// The open entry, set like a page: its date, journal, tags and star above the writing.
struct EntryPage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ZStack {
            Color.page
            if let document = model.document {
                VStack(spacing: 0) {
                    PageHeader(document: document)
                    ZStack(alignment: .top) {
                        EditorView(document: document, library: model.library, scale: model.settings.textScale,
                                   isEditable: true)
                        if document.entry.isEmpty {
                            StartingPoints(document: document)
                                .padding(.top, 86 * model.settings.textScale)
                        }
                    }
                }
            } else {
                Text("Choose an entry, or start a new one with ⌘N.")
                    .type(.ui).foregroundStyle(Color.ink2)
            }
        }
    }
}

private struct PageHeader: View {
    @Environment(AppModel.self) private var model
    @Bindable var document: EntryDocument
    @State private var choosingDay = false

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.s) {
            HStack(alignment: .center, spacing: DS.Space.m) {
                Button {
                    choosingDay = true
                } label: {
                    ViewThatFits(in: .horizontal) {
                        Text(DayFormat.page(document.entry.day))
                        Text(DayFormat.pageShort(document.entry.day))
                        Text(DayFormat.pageShortest(document.entry.day))
                    }
                    .type(.dateDisplay)
                    .lineLimit(1)
                    .foregroundStyle(Color.ink)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Date, \(DayFormat.page(document.entry.day))")
                .accessibilityHint("Changes the day this entry belongs to")
                .popover(isPresented: $choosingDay, arrowEdge: .bottom) {
                    DayPicker(selection: document.entry.day) { day in
                        document.entry.day = day
                        document.markChanged()
                        model.selectedDay = day
                        choosingDay = false
                    }
                }
                Spacer()
                Button {
                    document.entry.starred.toggle()
                    document.markChanged()
                } label: {
                    Glyph(document.entry.starred ? .starFilled : .star, color: document.entry.starred ? .star : .ink2)
                }
                .buttonStyle(IconButtonStyle(isOn: document.entry.starred))
                .accessibilityLabel(document.entry.starred ? "Starred" : "Star")
                .accessibilityAddTraits(document.entry.starred ? .isSelected : [])
                Menu {
                    Button("Insert Photo or File…") { EditorBridge.current?.chooseFiles() }
                    Button("Version History…") { model.showingVersionHistory = true }
                        .disabled(document.isDraft)
                    Button("Print Entry…") { PrintController.printEntries([document.entry], model: model) }
                    Divider()
                    Button("Delete Entry…") { model.showingDeleteConfirmation = true }
                } label: {
                    Glyph(.more, size: 16, color: .ink2, weight: 2.5)
                        .frame(width: DS.Size.iconButton, height: DS.Size.iconButton)
                        .contentShape(Circle())
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .fixedSize()
                .accessibilityLabel("More")
            }
            HStack(spacing: DS.Space.s) {
                JournalPicker(document: document)
                TagEditor(document: document)
                Spacer(minLength: 0)
                Text(DayFormat.time(document.entry.createdAt)).type(.caption).foregroundStyle(Color.ink2)
            }
        }
        .padding(.horizontal, DS.Space.xl)
        .padding(.top, DS.Space.l)
        .padding(.bottom, DS.Space.s)
        .frame(maxWidth: DS.Size.pageWidth + 2 * DS.Space.xl)
        .frame(maxWidth: .infinity)
        .overlay(alignment: .bottom) { Hairline().padding(.horizontal, DS.Space.xl) }
    }
}

private struct JournalPicker: View {
    @Environment(AppModel.self) private var model
    @Bindable var document: EntryDocument

    var body: some View {
        let journal = model.journal(document.entry.journalID)
        Menu {
            ForEach(model.contents.journals) { option in
                Button {
                    document.entry.journalID = option.id
                    document.markChanged()
                } label: {
                    Text(option.id == journal?.id ? "✓ \(option.name)" : option.name)
                }
            }
        } label: {
            HStack(spacing: DS.Space.xs) {
                Circle().fill(Color.journal(journal?.color ?? .leaf)).frame(width: 8, height: 8)
                Text(journal?.name ?? "Journal").type(.small).foregroundStyle(Color.ink)
                Glyph(.chevronDown, size: 10, color: .ink2)
            }
            .padding(.horizontal, DS.Space.s)
            .frame(height: 24)
            .background(Color.well, in: Capsule(style: .circular))
            .overlay(Capsule(style: .circular).strokeBorder(Color.rule))
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel("Journal, \(journal?.name ?? "")")
    }
}

/// Tags as chips; type a new one and press Return.
struct TagEditor: View {
    @Bindable var document: EntryDocument
    @State private var newTag = ""
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: DS.Space.xs) {
            ForEach(document.entry.tags, id: \.self) { tag in
                HStack(spacing: 3) {
                    Text("#\(tag)").type(.small).foregroundStyle(Color.ink2)
                    Button {
                        document.entry.tags.removeAll { $0 == tag }
                        document.markChanged()
                    } label: {
                        Glyph(.close, size: 9, color: .ink2, weight: 2)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Remove tag \(tag)")
                }
                .padding(.horizontal, DS.Space.s)
                .frame(height: 24)
                .background(Color.well, in: Capsule(style: .circular))
            }
            HStack(spacing: 3) {
                Glyph(.tag, size: 12, color: .ink2)
                TextField("Add tag", text: $newTag, prompt: Text("Add tag").foregroundStyle(Color.ink3))
                    .textFieldStyle(.plain)
                    .type(.small)
                    .frame(width: focused ? 110 : 60)
                    .focused($focused)
                    .onSubmit(add)
                    .accessibilityLabel("Add tag")
            }
            .padding(.horizontal, DS.Space.s)
            .frame(height: 24)
            .overlay(Capsule(style: .circular).strokeBorder(focused ? Color.leaf : Color.rule, lineWidth: focused ? 2 : 1))
        }
    }

    private func add() {
        let tags = newTag.split(separator: ",").map(String.init)
        document.entry.tags = Tags.merge(document.entry.tags + tags)
        newTag = ""
        document.markChanged()
    }
}

/// Offered on an empty page: the person's templates and today's prompt.
private struct StartingPoints: View {
    @Environment(AppModel.self) private var model
    let document: EntryDocument

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.m) {
            if !model.contents.templates.isEmpty {
                Text("Start from a template").type(.small).foregroundStyle(Color.ink2)
                FlowRow(spacing: DS.Space.s) {
                    ForEach(model.contents.templates) { template in
                        Button(template.name) { document.replaceBody(template.body) }
                            .buttonStyle(.bordered)
                    }
                }
            }
            if let prompt = StarterContent.prompt(for: document.entry.day, from: model.contents.prompts) {
                Text("Or answer a prompt").type(.small).foregroundStyle(Color.ink2).padding(.top, DS.Space.xs)
                Button {
                    document.replaceBody("## \(prompt)\n\n")
                } label: {
                    Text(prompt).type(.readingTitle).foregroundStyle(Color.leafText)
                }
                .buttonStyle(.plain)
                .accessibilityHint("Starts the entry with this prompt as its heading")
            }
        }
        .frame(maxWidth: DS.Size.pageWidth, alignment: .leading)
        .padding(.horizontal, DS.Space.xl + 6)
        .frame(maxWidth: .infinity)
    }
}

/// A simple wrapping row for pills.
struct FlowRow: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 600
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x + size.width > width, x > 0 { x = 0; y += rowHeight + spacing; rowHeight = 0 }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: width, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x + size.width > bounds.maxX, x > bounds.minX { x = bounds.minX; y += rowHeight + spacing; rowHeight = 0 }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

/// Dayleaf's own small month picker for choosing a day.
struct DayPicker: View {
    let selection: DayKey
    let onPick: (DayKey) -> Void
    @State private var month: DayKey

    init(selection: DayKey, onPick: @escaping (DayKey) -> Void) {
        self.selection = selection
        self.onPick = onPick
        _month = State(initialValue: DayKey(year: selection.year, month: selection.month, day: 1))
    }

    var body: some View {
        VStack(spacing: DS.Space.s) {
            HStack {
                Button { shift(-1) } label: { Glyph(.chevronLeft, size: 12) }
                    .buttonStyle(IconButtonStyle(size: 22))
                    .accessibilityLabel("Previous month")
                Spacer()
                Text(DayFormat.month(month)).type(.uiStrong).foregroundStyle(Color.ink)
                Spacer()
                Button { shift(1) } label: { Glyph(.chevronRight, size: 12) }
                    .buttonStyle(IconButtonStyle(size: 22))
                    .accessibilityLabel("Next month")
            }
            let count = Calendar.current.range(of: .day, in: .month, for: month.date())?.count ?? 30
            let leading = (Calendar.current.component(.weekday, from: month.date()) - Calendar.current.firstWeekday + 7) % 7
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(28), spacing: 2), count: 7), spacing: 2) {
                ForEach(0..<(leading + count), id: \.self) { i in
                    if i < leading {
                        Color.clear.frame(height: 28)
                    } else {
                        let day = DayKey(year: month.year, month: month.month, day: i - leading + 1)
                        Button { onPick(day) } label: {
                            Text("\(day.day)").type(day == selection ? .uiStrong : .ui)
                                .foregroundStyle(day == selection ? Color.onLeaf : Color.ink)
                                .frame(width: 28, height: 28)
                                .background(Circle().fill(day == selection ? Color.leaf : .clear))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(DayFormat.long(day))
                        .accessibilityAddTraits(day == selection ? .isSelected : [])
                    }
                }
            }
            Button("Today") { onPick(.today) }
                .buttonStyle(.borderless)
        }
        .padding(DS.Space.m)
        .background(Color.page)
    }

    private func shift(_ offset: Int) {
        let date = Calendar.current.date(byAdding: .month, value: offset, to: month.date()) ?? month.date()
        let key = DayKey(date: date)
        month = DayKey(year: key.year, month: key.month, day: 1)
    }
}
