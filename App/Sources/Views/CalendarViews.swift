import DayleafCore
import SwiftUI

/// A month of days. Days with entries carry a small leaf; arrow keys move the day, Return opens it.
struct MonthGrid: View {
    @Environment(AppModel.self) private var model
    @FocusState private var focused: Bool

    var body: some View {
        let month = model.visibleMonth
        let written = model.writtenDays
        VStack(spacing: DS.Space.s) {
            HStack {
                Text(DayFormat.month(month)).type(.uiStrong).foregroundStyle(Color.ink)
                Spacer()
                Button { shiftMonth(-1) } label: { Glyph(.chevronLeft, size: 14) }
                    .buttonStyle(IconButtonStyle(size: 24))
                    .accessibilityLabel("Previous month")
                Button("Today") { model.show(day: .today) }
                    .buttonStyle(.borderless)
                Button { shiftMonth(1) } label: { Glyph(.chevronRight, size: 14) }
                    .buttonStyle(IconButtonStyle(size: 24))
                    .accessibilityLabel("Next month")
            }
            let symbols = weekdaySymbols
            HStack(spacing: 0) {
                ForEach(Array(symbols.enumerated()), id: \.offset) { _, symbol in
                    Text(symbol).type(.caption).foregroundStyle(Color.ink2).frame(maxWidth: .infinity)
                }
            }
            .accessibilityHidden(true)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 2) {
                ForEach(cells(for: month), id: \.self) { cell in
                    if let day = cell.day {
                        DayCell(day: day, isWritten: written.contains(day), isSelected: model.selectedDay == day)
                    } else {
                        Color.clear.frame(height: 34)
                    }
                }
            }
        }
        .focusable()
        .focused($focused)
        .focusEffectDisabled()
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.control).strokeBorder(Color.leaf, lineWidth: 2).padding(-4).opacity(focused ? 1 : 0))
        .onKeyPress(.leftArrow) { model.moveDay(by: -1); return .handled }
        .onKeyPress(.rightArrow) { model.moveDay(by: 1); return .handled }
        .onKeyPress(.upArrow) { model.moveDay(by: -7); return .handled }
        .onKeyPress(.downArrow) { model.moveDay(by: 7); return .handled }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Calendar, \(DayFormat.month(month))")
    }

    private var weekdaySymbols: [String] {
        let calendar = Calendar.journal
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        let first = calendar.firstWeekday - 1
        return Array(symbols[first...] + symbols[..<first])
    }

    private struct Cell: Hashable {
        let index: Int
        let day: DayKey?
    }

    private func cells(for month: DayKey) -> [Cell] {
        let calendar = Calendar.journal
        let first = month.date()
        let weekday = calendar.component(.weekday, from: first)
        let leading = (weekday - calendar.firstWeekday + 7) % 7
        let count = calendar.range(of: .day, in: .month, for: first)?.count ?? 30
        var cells = (0..<leading).map { Cell(index: $0, day: nil) }
        for d in 1...count {
            cells.append(Cell(index: leading + d, day: DayKey(year: month.year, month: month.month, day: d)))
        }
        return cells
    }

    private func shiftMonth(_ offset: Int) {
        let date = Calendar.journal.date(byAdding: .month, value: offset, to: model.visibleMonth.date()) ?? Date()
        let key = DayKey(date: date)
        model.visibleMonth = DayKey(year: key.year, month: key.month, day: 1)
    }
}

private struct DayCell: View {
    @Environment(AppModel.self) private var model
    let day: DayKey
    let isWritten: Bool
    let isSelected: Bool

    var body: some View {
        let isToday = day == .today
        Button {
            model.show(day: day)
        } label: {
            VStack(spacing: 1) {
                Text("\(day.day)")
                    .type(isToday ? .uiStrong : .ui)
                    .foregroundStyle(isToday ? Color.leafText : (day > .today ? Color.ink2 : Color.ink))
                    .monospacedDigit()
                Glyph(.leaf, size: 9, color: isWritten ? .leafText : .clear, weight: 2)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 34)
            .background(Circle().fill(isSelected ? Color.leafWash : .clear).frame(width: 34, height: 34))
            .overlay(Circle().strokeBorder(Color.leaf, lineWidth: 1.5).frame(width: 34, height: 34).opacity(isSelected ? 1 : 0))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(day == .today ? "Today, \(DayFormat.long(day))" : DayFormat.long(day))
        .accessibilityValue(isWritten ? "written" : "")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// The year as a branch: one twig per month, a leaf for each day written, in the colour of its journal.
struct YearView: View {
    @Environment(AppModel.self) private var model
    @State private var hovered: DayKey?
    @State private var cursor: DayKey?
    @FocusState private var focused: Bool

    var body: some View {
        let year = model.shownYear
        let days = dayInfo(year: year)
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: DS.Space.m) {
                Text(String(year)).type(.display).foregroundStyle(Color.ink)
                    .accessibilityAddTraits(.isHeader)
                Text(summaryLine(days.count, year: year)).type(.ui).foregroundStyle(Color.ink2)
                Spacer()
                Button { model.shownYear -= 1 } label: { Glyph(.chevronLeft, size: 14) }
                    .buttonStyle(IconButtonStyle())
                    .accessibilityLabel("Previous year")
                Button { model.shownYear += 1 } label: { Glyph(.chevronRight, size: 14) }
                    .buttonStyle(IconButtonStyle())
                    .accessibilityLabel("Next year")
                    .disabled(year >= DayKey.today.year)
            }
            .padding(.horizontal, DS.Space.xl)
            .padding(.top, DS.Space.l)
            .padding(.bottom, DS.Space.l)

            GeometryReader { geo in
                let layout = BranchLayout(size: geo.size)
                Canvas { context, _ in
                    drawBranch(context: context, layout: layout, year: year, days: days)
                }
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    if case let .active(point) = phase { hovered = layout.day(at: point, year: year) } else { hovered = nil }
                }
                .onTapGesture { point in
                    if let day = layout.day(at: point, year: year), days[day] != nil { model.show(day: day) }
                }
                .overlay(alignment: .topLeading) {
                    if let hovered, let point = Optional(layout.point(for: hovered)) {
                        Text(tooltip(for: hovered, info: days[hovered]))
                            .type(.small)
                            .foregroundStyle(Color.page)
                            .padding(.horizontal, DS.Space.s)
                            .padding(.vertical, DS.Space.xs)
                            .background(Color.ink, in: Capsule(style: .circular))
                            .fixedSize()
                            .offset(x: min(point.x - 40, geo.size.width - 200), y: point.y - 40)
                            .allowsHitTesting(false)
                    }
                }
            }
            .padding(.horizontal, DS.Space.xl)
            .padding(.bottom, DS.Space.xl)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Year \(String(year)), \(summaryLine(days.count, year: year))")
            .accessibilityValue(cursor.map { tooltip(for: $0, info: days[$0]) } ?? "Use the arrow keys to move between days")
            .accessibilityAdjustableAction { direction in
                moveCursor(direction == .increment ? 1 : -1)
            }
            .accessibilityAction(named: "Open Day") {
                if let cursor, days[cursor] != nil { model.show(day: cursor) }
            }
        }
        .background(Color.paper)
        .focusable()
        .focused($focused)
        .focusEffectDisabled()
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.control).strokeBorder(Color.leaf, lineWidth: 2).padding(4).opacity(focused ? 1 : 0))
        .onKeyPress(.leftArrow) { moveCursor(-1); return .handled }
        .onKeyPress(.rightArrow) { moveCursor(1); return .handled }
        .onKeyPress(.upArrow) { moveCursor(-31); return .handled }
        .onKeyPress(.downArrow) { moveCursor(31); return .handled }
        .onKeyPress(.return) {
            if let cursor { model.show(day: cursor) }
            return .handled
        }
        .onAppear { focused = true }
    }

    struct DayInfo {
        var count: Int
        var words: Int
        var color: JournalColor
        var journal: String
    }

    private func dayInfo(year: Int) -> [DayKey: DayInfo] {
        var result: [DayKey: DayInfo] = [:]
        for s in model.filteredSummaries where s.day.year == year {
            let journal = model.journal(s.journalID)
            let color = journal?.color ?? .leaf
            if var info = result[s.day] {
                info.count += 1
                info.words += s.wordCount
                result[s.day] = info
            } else {
                result[s.day] = DayInfo(count: 1, words: s.wordCount, color: color, journal: journal?.name ?? "")
            }
        }
        return result
    }

    private func summaryLine(_ count: Int, year: Int) -> String {
        if count == 0 { return year == DayKey.today.year ? "No leaves yet this year." : "Nothing written in \(year)." }
        return count == 1 ? "1 day written" : "\(count) days written"
    }

    private func tooltip(for day: DayKey, info: DayInfo?) -> String {
        guard let info else { return DayFormat.long(day) }
        return "\(DayFormat.long(day)) · \(info.count == 1 ? "1 entry" : "\(info.count) entries") · \(info.journal)"
    }

    private func moveCursor(_ offset: Int) {
        let year = model.shownYear
        var day = cursor ?? (DayKey.today.year == year ? .today : DayKey(year: year, month: 1, day: 1))
        if abs(offset) == 31 {
            let date = Calendar.journal.date(byAdding: .month, value: offset > 0 ? 1 : -1, to: day.date()) ?? day.date()
            day = DayKey(date: date)
        } else {
            day = day.adding(days: offset)
        }
        guard day.year == year else { return }
        cursor = day
        hovered = day
    }

    private func drawBranch(context: GraphicsContext, layout: BranchLayout, year: Int, days: [DayKey: DayInfo]) {
        let today = DayKey.today
        let stem = Color.controlEdge.opacity(0.9)
        for month in 1...12 {
            let y = layout.rowY(month)
            // Month label.
            let name = Calendar.journal.shortMonthSymbols[month - 1]
            context.draw(Text(name).font(DS.font(.small, scale: model.settings.textScale)).foregroundStyle(Color.ink2),
                         at: CGPoint(x: layout.labelWidth - 12, y: y), anchor: .trailing)
            // The twig: a gentle curve.
            var twig = Path()
            twig.move(to: CGPoint(x: layout.labelWidth, y: y))
            twig.addCurve(to: CGPoint(x: layout.twigEnd, y: y - 2),
                          control1: CGPoint(x: layout.labelWidth + layout.twigLength * 0.35, y: y + 4),
                          control2: CGPoint(x: layout.labelWidth + layout.twigLength * 0.7, y: y - 5))
            context.stroke(twig, with: .color(stem), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
            let count = Calendar.journal.range(of: .day, in: .month, for: DayKey(year: year, month: month, day: 1).date())?.count ?? 30
            for d in 1...count {
                let day = DayKey(year: year, month: month, day: d)
                let point = layout.point(for: day)
                if let info = days[day] {
                    let size = min(layout.leafMax, layout.leafMin + CGFloat(info.words) / 60)
                    let up = d % 2 == 0
                    let leaf = leafPath(at: point, size: size, up: up)
                    context.fill(leaf, with: .color(.journal(info.color)))
                    if info.count > 1 {
                        context.fill(Path(ellipseIn: CGRect(x: point.x - 1.5, y: point.y - 1.5, width: 3, height: 3)), with: .color(.journal(info.color)))
                    }
                } else if day <= today {
                    context.fill(Path(ellipseIn: CGRect(x: point.x - 1.5, y: point.y - 1.5, width: 3, height: 3)), with: .color(stem.opacity(0.7)))
                }
                if day == today || day == hovered || day == cursor {
                    context.stroke(Path(ellipseIn: CGRect(x: point.x - 9, y: point.y - 9, width: 18, height: 18)),
                                   with: .color(day == today ? .leaf : .ink2), lineWidth: 1.5)
                }
            }
        }
    }

    private func leafPath(at point: CGPoint, size: CGFloat, up: Bool) -> Path {
        // A leaf growing from the twig, tilted forward, alternating above and below.
        var p = Path()
        p.move(to: .zero)
        p.addQuadCurve(to: CGPoint(x: size, y: 0), control: CGPoint(x: size * 0.5, y: -size * 0.42))
        p.addQuadCurve(to: .zero, control: CGPoint(x: size * 0.5, y: size * 0.42))
        let angle: Double = up ? -55 : 55
        return p.applying(CGAffineTransform(rotationAngle: angle * .pi / 180)).applying(CGAffineTransform(translationX: point.x, y: point.y))
    }
}

/// Where each day sits on the branch.
struct BranchLayout {
    let size: CGSize
    let labelWidth: CGFloat = 52
    var twigEnd: CGFloat { size.width - 12 }
    var twigLength: CGFloat { twigEnd - labelWidth }
    var rowHeight: CGFloat { max(30, size.height / 12) }
    var leafMin: CGFloat { min(16, rowHeight * 0.42) }
    var leafMax: CGFloat { min(24, rowHeight * 0.62) }

    func rowY(_ month: Int) -> CGFloat { rowHeight * (CGFloat(month) - 0.5) }

    func point(for day: DayKey) -> CGPoint {
        let x = labelWidth + 10 + (twigLength - 26) * CGFloat(day.day - 1) / 30
        let t = (x - labelWidth) / max(1, twigLength)
        // Follow the twig's curve approximately.
        let bend = 4 * sin(.pi * t) * (t < 0.5 ? 1 : -0.8)
        return CGPoint(x: x, y: rowY(day.month) + bend)
    }

    func day(at point: CGPoint, year: Int) -> DayKey? {
        let month = Int(point.y / rowHeight) + 1
        guard (1...12).contains(month), point.x >= labelWidth else { return nil }
        let d = Int(((point.x - labelWidth - 10) / max(1, twigLength - 26) * 30).rounded()) + 1
        let count = Calendar.journal.range(of: .day, in: .month, for: DayKey(year: year, month: month, day: 1).date())?.count ?? 30
        guard (1...count).contains(d) else { return nil }
        return DayKey(year: year, month: month, day: d)
    }
}

/// The search field and its filters: tag, dates, starred, has photos.
struct SearchControls: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.s) {
            HStack(spacing: DS.Space.xs) {
                Menu {
                    Button("Any Tag") { model.query.tags = []; model.refreshSearch() }
                    Divider()
                    ForEach(model.tagCounts.prefix(40), id: \.tag) { item in
                        Button("\(item.tag) (\(item.count))") { model.query.tags = [item.tag]; model.refreshSearch() }
                    }
                } label: {
                    Chip(text: model.query.tags.first.map { "#\($0)" } ?? "Tag", isOn: !model.query.tags.isEmpty)
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .fixedSize()
                .accessibilityLabel("Tag filter")
                .accessibilityValue(model.query.tags.first ?? "Any tag")

                Menu {
                    Button("Any Time") { setRange(nil, nil) }
                    Divider()
                    Button("Last 7 Days") { setRange(DayKey.today.adding(days: -6), .today) }
                    Button("Last 30 Days") { setRange(DayKey.today.adding(days: -29), .today) }
                    Button("This Year") { setRange(DayKey(year: DayKey.today.year, month: 1, day: 1), .today) }
                    Button("Last Year") {
                        let y = DayKey.today.year - 1
                        setRange(DayKey(year: y, month: 1, day: 1), DayKey(year: y, month: 12, day: 31))
                    }
                } label: {
                    Chip(text: rangeLabel, isOn: model.query.from != nil)
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .fixedSize()
                .accessibilityLabel("Date filter")
                .accessibilityValue(rangeLabel)

                Button { model.query.starredOnly.toggle(); model.refreshSearch() } label: {
                    Chip(text: "Starred", isOn: model.query.starredOnly)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(model.query.starredOnly ? .isSelected : [])

                Button { model.query.photosOnly.toggle(); model.refreshSearch() } label: {
                    Chip(text: "Photos", isOn: model.query.photosOnly)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Has photos")
                .accessibilityAddTraits(model.query.photosOnly ? .isSelected : [])
            }
            if !model.query.isEmpty {
                Text(model.searchResults.count == 1 ? "1 entry" : "\(model.searchResults.count) entries")
                    .type(.caption).foregroundStyle(Color.ink2)
            }
        }
        .padding(.horizontal, DS.Space.l)
        .padding(.top, DS.Space.m)
        .padding(.bottom, DS.Space.m)
    }

    private var rangeLabel: String {
        guard let from = model.query.from, let to = model.query.to else { return "Any Time" }
        return "\(from.date().formatted(.dateTime.day().month(.abbreviated))) to \(to.date().formatted(.dateTime.day().month(.abbreviated).year()))"
    }

    private func setRange(_ from: DayKey?, _ to: DayKey?) {
        model.query.from = from
        model.query.to = to
        model.refreshSearch()
    }
}
