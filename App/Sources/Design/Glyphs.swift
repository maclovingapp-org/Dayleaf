import AppKit
import SwiftUI

/// Dayleaf's icons by role, drawn with SF Symbols so they match the system and scale with text.
enum GlyphName: String, CaseIterable {
    case leaf, today, timeline, calendar, branch, star, starFilled, search, lock, unlock, tag, photo, paperclip
    case plus, gear, journal, onThisDay, chevronLeft, chevronRight, chevronDown, close, more, check, trash
    case export, importFile, print, history, quick, bell, key, fingerprint, warning, sun, filter, sidebar

    /// The SF Symbol for this role.
    var symbol: String {
        switch self {
        case .leaf: "leaf"
        case .today: "sun.max"
        case .timeline: "list.bullet.rectangle"
        case .calendar: "calendar"
        case .branch: "chart.dots.scatter"
        case .star: "star"
        case .starFilled: "star.fill"
        case .search: "magnifyingglass"
        case .lock: "lock"
        case .unlock: "lock.open"
        case .tag: "tag"
        case .photo: "photo"
        case .paperclip: "paperclip"
        case .plus: "plus"
        case .gear: "gearshape"
        case .journal: "books.vertical"
        case .onThisDay: "clock.arrow.circlepath"
        case .chevronLeft: "chevron.left"
        case .chevronRight: "chevron.right"
        case .chevronDown: "chevron.down"
        case .close: "xmark"
        case .more: "ellipsis"
        case .check: "checkmark"
        case .trash: "trash"
        case .export: "square.and.arrow.up"
        case .importFile: "square.and.arrow.down"
        case .print: "printer"
        case .history: "clock"
        case .quick: "square.and.pencil"
        case .bell: "bell"
        case .key: "key"
        case .fingerprint: "touchid"
        case .warning: "exclamationmark.triangle"
        case .sun: "sun.max"
        case .filter: "line.3.horizontal.decrease"
        case .sidebar: "sidebar.left"
        }
    }
}

/// A symbol at a size and colour, centred in a square slot of that size.
struct Glyph: View {
    let name: GlyphName
    var size: CGFloat = DS.Size.glyph
    var color: Color = .ink2
    var weight: CGFloat = 1.5

    init(_ name: GlyphName, size: CGFloat = DS.Size.glyph, color: Color = .ink2, weight: CGFloat = 1.5) {
        self.name = name
        self.size = size
        self.color = color
        self.weight = weight
    }

    var body: some View {
        Image(systemName: name.symbol)
            .font(.system(size: size, weight: weight >= 2 ? .semibold : .regular))
            .imageScale(.medium)
            .foregroundStyle(color)
            .frame(width: size + 4, height: size + 4)
            .accessibilityHidden(true)
    }
}
