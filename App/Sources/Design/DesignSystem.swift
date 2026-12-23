import AppKit
import DayleafCore
import SwiftUI

/// Dayleaf's design tokens: colours by role, type, spacing, radii and motion. Views use these, never literals.
/// Native macOS look: system colours and accent, the system font, Liquid Glass only on bar controls.
/// See docs/design-system.md.
enum DS {
    // MARK: Colour roles

    /// A colour with light, dark and Increase Contrast variants.
    static func dynamic(_ light: UInt32, _ dark: UInt32, highLight: UInt32? = nil, highDark: UInt32? = nil) -> NSColor {
        NSColor(name: nil) { appearance in
            let match = appearance.bestMatch(from: [.aqua, .darkAqua, .accessibilityHighContrastAqua,
                                                    .accessibilityHighContrastDarkAqua])
            switch match {
            case .darkAqua: return NSColor(hex: dark)
            case .accessibilityHighContrastAqua: return NSColor(hex: highLight ?? light)
            case .accessibilityHighContrastDarkAqua: return NSColor(hex: highDark ?? dark)
            default: return NSColor(hex: light)
            }
        }
    }

    /// System colours by role (macOS native look). Content colours (journals) are the only fixed hues.
    enum Palette {
        /// The window behind everything.
        static let paper = NSColor.windowBackgroundColor
        /// The opaque content container, cards and the page.
        static let page = NSColor.controlBackgroundColor
        /// The sidebar draws on the window material, so it has no fill of its own.
        static let sidebar = NSColor.clear
        /// Fields, chips and wells.
        static let well = NSColor.quaternarySystemFill
        static let ink = NSColor.labelColor
        static let ink2 = NSColor.secondaryLabelColor
        static let ink3 = NSColor.tertiaryLabelColor
        static let rule = NSColor.separatorColor
        static let controlEdge = NSColor.separatorColor
        /// The system accent from System Settings.
        static let leaf = NSColor.controlAccentColor
        static let onLeaf = NSColor.alternateSelectedControlTextColor
        static let leafText = NSColor.controlAccentColor
        /// A selected row: a light wash of the accent, so its text stays label-coloured.
        static let leafWash = NSColor(name: nil) { _ in NSColor.controlAccentColor.withAlphaComponent(0.16) }
        static let hover = NSColor.quaternaryLabelColor
        static let danger = NSColor.systemRed
        static let onDanger = NSColor.white
        static let star = NSColor.systemOrange
        static let highlight = NSColor.findHighlightColor
        static let scrim = NSColor.black
    }

    /// The colour of a journal: a system colour, so it adapts to appearance and Increase Contrast.
    static func journal(_ color: JournalColor) -> NSColor {
        switch color {
        case .leaf: .systemGreen
        case .river: .systemTeal
        case .clay: .systemOrange
        case .plum: .systemPurple
        case .ochre: .systemYellow
        case .slate: .systemGray
        }
    }

    // MARK: Type

    /// Interface text is the system font in four sizes (11, 13, 15, 22). The person's writing is set in
    /// New York, the system serif.
    enum Role {
        case caption      // 11
        case small        // 11
        case ui           // 13, controls and lists
        case uiStrong     // 13 semibold
        case section      // 11 semibold, section labels
        case button       // 13 medium
        case title        // 15 semibold, sheet and page titles
        case readingSmall // 13, snippets
        case readingTitle // 13 semibold, entry titles in lists
        case dateDisplay  // 22 semibold, the page's date
        case display      // 22 semibold, lock and setup titles
        case number       // 22 semibold, counts

        var size: CGFloat {
            switch self {
            case .caption, .small, .section: 11
            case .ui, .uiStrong, .button, .readingSmall, .readingTitle: 13
            case .title: 15
            case .dateDisplay, .display, .number: 22
            }
        }

        var weight: NSFont.Weight {
            switch self {
            case .uiStrong, .readingTitle, .section, .title, .dateDisplay, .display, .number: .semibold
            case .button: .medium
            default: .regular
            }
        }
    }

    static func nsFont(_ role: Role, scale: CGFloat = 1) -> NSFont {
        NSFont.systemFont(ofSize: (role.size * scale).rounded(), weight: role.weight)
    }

    static func font(_ role: Role, scale: CGFloat = 1) -> Font {
        Font(nsFont(role, scale: scale))
    }

    // MARK: Spacing, radii, sizes

    enum Space {
        static let xxs: CGFloat = 2
        static let xs: CGFloat = 4
        static let s: CGFloat = 8
        static let m: CGFloat = 12
        static let l: CGFloat = 16
        static let xl: CGFloat = 24
        static let xxl: CGFloat = 32
        static let page: CGFloat = 56
    }

    enum Radius {
        static let chip: CGFloat = 6
        static let control: CGFloat = 8
        static let card: CGFloat = 12
        static let panel: CGFloat = 16
    }

    enum Size {
        static let sidebar: CGFloat = 228
        static let list: CGFloat = 316
        static let row: CGFloat = 28
        static let controlHeight: CGFloat = 30
        static let iconButton: CGFloat = 28
        static let glyph: CGFloat = 14
        static let pageWidth: CGFloat = 680
        static let topBar: CGFloat = 52
        static let hairline: CGFloat = 1
        static let focusRing: CGFloat = 2
        /// The main-window profile.
        static let containerMargin: CGFloat = 12
        static let containerRadius: CGFloat = 12
        static let barControl: CGFloat = 36
        static let trafficLights: CGFloat = 46
        /// Sidebar rows: 14 pt symbols in an 18 pt column.
        static let iconColumn: CGFloat = 18
    }

    // MARK: Motion

    enum Motion {
        static let quick = Animation.easeOut(duration: 0.14)
        static let standard = Animation.easeInOut(duration: 0.24)
    }
}

extension NSColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
    }
}

extension Color {
    static let paper = Color(nsColor: DS.Palette.paper)
    static let page = Color(nsColor: DS.Palette.page)
    static let sidebar = Color(nsColor: DS.Palette.sidebar)
    static let well = Color(nsColor: DS.Palette.well)
    static let ink = Color(nsColor: DS.Palette.ink)
    static let ink2 = Color(nsColor: DS.Palette.ink2)
    static let ink3 = Color(nsColor: DS.Palette.ink3)
    static let rule = Color(nsColor: DS.Palette.rule)
    static let controlEdge = Color(nsColor: DS.Palette.controlEdge)
    static let leaf = Color(nsColor: DS.Palette.leaf)
    static let onLeaf = Color(nsColor: DS.Palette.onLeaf)
    static let leafText = Color(nsColor: DS.Palette.leafText)
    static let leafWash = Color(nsColor: DS.Palette.leafWash)
    static let hoverWash = Color(nsColor: DS.Palette.hover)
    static let danger = Color(nsColor: DS.Palette.danger)
    static let onDanger = Color(nsColor: DS.Palette.onDanger)
    static let star = Color(nsColor: DS.Palette.star)
    static let highlight = Color(nsColor: DS.Palette.highlight)
    static let scrim = Color(nsColor: DS.Palette.scrim)

    static func journal(_ color: JournalColor) -> Color { Color(nsColor: DS.journal(color)) }
}

/// The interface text size the person chose (View › Make Text Bigger), applied to every role.
private struct TextScaleKey: EnvironmentKey {
    static let defaultValue: CGFloat = 1
}

extension EnvironmentValues {
    var textScale: CGFloat {
        get { self[TextScaleKey.self] }
        set { self[TextScaleKey.self] = newValue }
    }
}

private struct RoleFont: ViewModifier {
    @Environment(\.textScale) private var scale
    let role: DS.Role
    func body(content: Content) -> some View {
        content.font(DS.font(role, scale: scale))
    }
}

extension View {
    /// Sets a type role, scaled by the person's text size.
    func type(_ role: DS.Role) -> some View { modifier(RoleFont(role: role)) }
}

/// Builds the fonts for the person's writing (New York) and for print. Interface text uses DS roles.
enum Fonts {
    /// The writing face: New York, the system serif.
    static func reading(size: CGFloat, weight: NSFont.Weight = .regular, italic: Bool = false) -> NSFont {
        let key = "reading-\(size)-\(weight.rawValue)-\(italic)"
        if let cached = cache.get(key) { return cached }
        var descriptor = NSFont.systemFont(ofSize: size, weight: weight).fontDescriptor
        descriptor = descriptor.withDesign(.serif) ?? descriptor
        if italic { descriptor = descriptor.withSymbolicTraits(.italic) }
        let font = NSFont(descriptor: descriptor, size: size) ?? NSFont.systemFont(ofSize: size, weight: weight)
        cache.set(key, font)
        return font
    }

    /// The interface face (the system font), for printed headers and other AppKit drawing.
    static func ui(size: CGFloat, weight: NSFont.Weight = .regular) -> NSFont {
        NSFont.systemFont(ofSize: size, weight: weight)
    }

    private static let cache = FontCache()
}

/// A small lock-protected cache; fonts are built on the main thread and while printing.
final class FontCache: @unchecked Sendable {
    private var fonts: [String: NSFont] = [:]
    private let lock = NSLock()
    func get(_ key: String) -> NSFont? { lock.withLock { fonts[key] } }
    func set(_ key: String, _ font: NSFont) { lock.withLock { fonts[key] = font } }
}
