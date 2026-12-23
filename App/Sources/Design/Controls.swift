import AppKit
import SwiftUI

/// Dayleaf's small shared controls. Buttons, switches, check boxes, fields and segmented choices are the native
/// macOS controls; the styles here only add hover and selection to icon buttons and rows.

/// A round button holding one glyph.
struct IconButtonStyle: ButtonStyle {
    var isOn = false
    var size: CGFloat = DS.Size.iconButton
    @Environment(\.isEnabled) private var isEnabled
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(width: size, height: size)
            .background(Circle().fill(isOn ? Color.leafWash : (configuration.isPressed ? .hoverWash : (hovering ? .hoverWash.opacity(0.7) : .clear))))
            .contentShape(Circle())
            .opacity(isEnabled ? 1 : 0.4)
            .onHover { hovering = $0 }
    }
}

/// A plain row-like button for lists and the sidebar.
struct RowButtonStyle: ButtonStyle {
    var isSelected = false
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .background(
                RoundedRectangle(cornerRadius: DS.Radius.control, style: .continuous)
                    .fill(isSelected ? Color.leafWash : (configuration.isPressed || hovering ? Color.hoverWash : .clear))
            )
            .onHover { hovering = $0 }
    }
}

/// A native switch with its label leading and the switch trailing, as in System Settings.
struct LeafSwitchStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: DS.Space.m) {
            configuration.label
                .type(.ui)
                .foregroundStyle(Color.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
            Toggle("", isOn: configuration.$isOn)
                .toggleStyle(.switch)
                .controlSize(.small)
                .labelsHidden()
                .accessibilityHidden(true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) { configuration.label }
        }
    }
}

/// A native check box.
struct LeafCheckboxStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Toggle(isOn: configuration.$isOn) { configuration.label.type(.ui) }
            .toggleStyle(.checkbox)
    }
}

/// A native rounded text field, with a red outline for an error.
struct FieldChrome: ViewModifier {
    var isFocused: Bool
    var isError = false

    func body(content: Content) -> some View {
        content
            .textFieldStyle(.roundedBorder)
            .controlSize(.large)
            .type(.ui)
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(Color.danger, lineWidth: 1.5)
                    .opacity(isError ? 1 : 0)
                    .allowsHitTesting(false)
            )
    }
}

extension View {
    func fieldChrome(focused: Bool, error: Bool = false) -> some View {
        modifier(FieldChrome(isFocused: focused, isError: error))
    }
}

/// A small rounded label: a tag, a filter, a count.
struct Chip: View {
    let text: String
    var isOn = false
    var dot: Color?

    var body: some View {
        HStack(spacing: DS.Space.xs) {
            if let dot { Circle().fill(dot).frame(width: 7, height: 7) }
            Text(text).type(.small).lineLimit(1)
        }
        .padding(.horizontal, DS.Space.s)
        .frame(height: 22)
        .foregroundStyle(isOn ? Color.onLeaf : Color.ink2)
        .background(isOn ? Color.leaf : Color.well, in: RoundedRectangle(cornerRadius: DS.Radius.chip))
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.chip).strokeBorder(isOn ? Color.clear : Color.rule))
    }
}

/// Sentence-case section labels ("Journals").
struct SectionLabel: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text)
            .type(.section)
            .foregroundStyle(Color.ink2)
            .accessibilityAddTraits(.isHeader)
    }
}

struct Hairline: View {
    var vertical = false
    var body: some View {
        Rectangle().fill(Color.rule)
            .frame(width: vertical ? DS.Size.hairline : nil, height: vertical ? nil : DS.Size.hairline)
    }
}

/// A native segmented choice of two to four options.
struct Segmented<Value: Hashable>: View {
    let options: [(Value, String)]
    @Binding var selection: Value

    var body: some View {
        Picker("", selection: $selection) {
            ForEach(options, id: \.0) { value, label in
                Text(label).tag(value)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
    }
}

/// The content of a native sheet: a title, then the sheet's controls, with standard sheet margins.
struct SheetCard<Content: View>: View {
    let title: String
    var width: CGFloat = 460
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.l) {
            Text(title).type(.title).foregroundStyle(Color.ink)
                .accessibilityAddTraits(.isHeader)
            content
        }
        .padding(20)
        .frame(width: width)
    }
}

/// A short status line with a glyph: errors, warnings and notes.
struct NoticeLine: View {
    enum Tone { case note, warning, error }
    let text: String
    var tone: Tone = .note

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: DS.Space.s) {
            Glyph(tone == .note ? .leaf : .warning, size: 14, color: tone == .error ? .danger : .ink2)
                .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 3 }
            Text(text).type(.small).foregroundStyle(tone == .error ? Color.danger : Color.ink2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Key caps for shortcuts.
struct KeyCaps: View {
    let keys: [String]
    /// Large caps for onboarding; small ones everywhere else.
    var large = false
    var body: some View {
        HStack(spacing: large ? 8 : 3) {
            ForEach(Array(keys.enumerated()), id: \.offset) { _, key in
                Text(key)
                    .type(large ? .number : .small)
                    .foregroundStyle(Color.ink)
                    .padding(.horizontal, large ? 14 : 6)
                    .frame(minWidth: large ? 48 : 20, minHeight: large ? 48 : 20)
                    .background(Color.well, in: RoundedRectangle(cornerRadius: large ? DS.Radius.control : 4))
                    .overlay(RoundedRectangle(cornerRadius: large ? DS.Radius.control : 4).strokeBorder(Color.controlEdge.opacity(0.7)))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(keys.joined(separator: " "))
    }
}
