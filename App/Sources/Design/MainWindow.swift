import AppKit
import SwiftUI

/// The main-window profile: a translucent window material behind the sidebar and margins, one opaque rounded
/// container for the content, and Liquid Glass only on the controls in the container's top bar.

/// The translucent surface behind the sidebar and the container's margins.
struct WindowMaterial: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .sidebar
        view.blendingMode = .behindWindow
        view.state = .followsWindowActiveState
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

/// The opaque rounded container that holds a screen's top bar and content.
struct ContentContainer<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: DS.Size.containerRadius, style: .continuous)
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.page, in: shape)
            .clipShape(shape)
            .shadow(color: .black.opacity(0.02), radius: 5, y: 1)
    }
}

/// A window with no sidebar (setup, lock, a problem): a strip for the traffic lights, then the container.
struct FramedWindow<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        ContentContainer { content }
            .padding(.top, 28)
            .padding([.horizontal, .bottom], DS.Size.containerMargin)
            .ignoresSafeArea()
    }
}

/// A screen's top bar, drawn first inside the container: 14 pt top and sides, 10 pt below.
struct TopBar<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        GlassEffectContainer(spacing: 10) {
            HStack(spacing: 10) { content }
        }
        .padding(.horizontal, 14)
        .padding(.top, 14)
        .padding(.bottom, 10)
        .frame(maxWidth: .infinity)
    }
}

/// Related bar buttons in one glass capsule.
struct BarGroup<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        HStack(spacing: 0) { content }
            .padding(.horizontal, 3)
            .frame(height: DS.Size.barControl)
            .glassEffect(.regular.interactive(), in: .capsule)
    }
}

/// A button inside a bar group: a capsule hover, 30 pt tall inside the 36 pt group (3 pt clearance all round).
struct BarButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.medium))
            .padding(.horizontal, 8)
            .frame(minWidth: 32, minHeight: DS.Size.barControl - 6)
            .opacity(isEnabled ? 1 : 0.35)
            .background(isHovered && isEnabled ? Color(nsColor: .quaternaryLabelColor) : .clear, in: Capsule())
            .contentShape(Capsule())
            .onHover { isHovered = $0 }
    }
}

/// The bar's search field, a glass capsule.
struct BarSearchField: View {
    @Binding var text: String
    var prompt: String
    var focus: FocusState<Bool>.Binding

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField(prompt, text: $text)
                .textFieldStyle(.plain)
                .focused(focus)
                .accessibilityLabel("Search")
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
                .help("Clear search")
            }
        }
        .font(.body)
        .padding(.horizontal, 12)
        .frame(height: DS.Size.barControl)
        .frame(minWidth: 170, idealWidth: 240, maxWidth: 280)
        .glassEffect(.regular, in: .capsule)
    }
}

/// One compact sidebar row, shared by the main sidebar and the Settings categories: 13 pt label, 14 pt symbol
/// in an 18 pt column, 8 pt gap, 28 pt tall, 8 pt corners.
struct SidebarRowLabel: View {
    let title: String
    let glyph: GlyphName
    var glyphColor: Color?
    var isSelected = false
    var count: Int?

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: glyph.symbol)
                .font(.system(size: 14))
                .foregroundStyle(glyphColor ?? (isSelected ? Color.leaf : Color.ink2))
                .frame(width: DS.Size.iconColumn)
            Text(title)
                .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                .foregroundStyle(Color.ink)
                .lineLimit(1)
            Spacer(minLength: 4)
            if let count {
                Text("\(count)")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.ink2)
                    .monospacedDigit()
            }
        }
        .padding(.horizontal, 8)
        .frame(height: DS.Size.row)
        .contentShape(Rectangle())
    }
}

/// A sidebar section heading: 11 pt semibold, secondary.
struct SidebarHeading: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(Color.ink2)
            .padding(.horizontal, 8)
            .padding(.top, 14)
            .padding(.bottom, 4)
            .accessibilityAddTraits(.isHeader)
    }
}
