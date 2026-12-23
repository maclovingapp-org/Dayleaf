import AppKit
import DayleafCore
import MaclovingOnboarding
import SwiftUI

/// Dayleaf's first-run pages, on the shared MaclovingOnboarding template in its native style.
@MainActor
enum Onboarding {
    /// The template's native look: the system font and controls, like the rest of Dayleaf.
    static var style: OnboardingStyle { .native }

    @OnboardingBuilder
    static func pages(model: AppModel) -> [OnboardingPage] {
        OnboardingPage.welcome(
            title: "Welcome to Dayleaf",
            message: "A private journal for your Mac. Write about your day, add photos, and look back whenever you like.",
            items: [
                OnboardingItem(symbol: "text.alignleft", title: "Write as you think",
                               detail: "Headings, lists and checklists appear as you type, with photos in the page."),
                OnboardingItem(symbol: "calendar", title: "Look back",
                               detail: "A calendar, a timeline, and what you wrote on this day in earlier years."),
                OnboardingItem(symbol: "lock", title: "Only yours",
                               detail: "Encrypted on this Mac with your passphrase. Nothing is sent anywhere."),
            ]
        )
        // The template's shortcut page shows the keys twice (caps and recorder) under a grey tile; this page
        // shows them once, as the control that changes them.
        OnboardingPage.custom(
            id: "shortcut",
            title: "Write without opening the window",
            message: "Press this anywhere for a small panel. It works while Dayleaf is locked too."
        ) {
            OnboardingShortcut().environment(model)
        }
        // Dayleaf's own switches, so on and off read clearly in both appearances.
        OnboardingPage.custom(
            id: "choices",
            title: "Two choices",
            message: "You can change both later in Settings."
        ) {
            OnboardingChoices().environment(model)
        }
        if model.phase == .setup {
            OnboardingPage.done(
                title: "Next, choose a passphrase",
                message: "It encrypts your journal. You’ll also get a recovery key to keep somewhere safe.",
                finishTitle: "Choose a Passphrase"
            ) { EmptyView() }
        } else {
            OnboardingPage.done(
                title: "You’re ready",
                message: "Today’s page is open. These keys get you around.",
                finishTitle: "Start Writing"
            ) {
                OnboardingKeyList(rows: [
                    ("New entry", ["⌘", "N"]),
                    ("Search", ["⌘", "F"]),
                    ("Lock Dayleaf", ["⇧", "⌘", "L"]),
                ])
            }
        }
    }

    static func showIfNeeded(model: AppModel) {
        MaclovingOnboarding.showIfNeeded(style: style) { pages(model: model) }
    }

    static func show(model: AppModel) {
        MaclovingOnboarding.show(style: style) { pages(model: model) }
    }

    static func eventModifiers(_ shortcut: Shortcut) -> EventModifiers {
        var result: EventModifiers = []
        if shortcut.modifiers & Shortcut.command != 0 { result.insert(.command) }
        if shortcut.modifiers & Shortcut.option != 0 { result.insert(.option) }
        if shortcut.modifiers & Shortcut.control != 0 { result.insert(.control) }
        if shortcut.modifiers & Shortcut.shift != 0 { result.insert(.shift) }
        return result
    }
}

/// The quick-entry shortcut as large key caps; clicking them records a new one.
private struct OnboardingShortcut: View {
    @Environment(AppModel.self) private var model
    @State private var recording = false

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.m) {
            ShortcutRecorder(recording: $recording, large: true) { shortcut in
                model.settings.quickEntryShortcut = shortcut
                if !QuickEntryController.shared.registerShortcut() {
                    model.settings.quickEntryShortcut = .defaultQuickEntry
                    QuickEntryController.shared.registerShortcut()
                }
            }
            Text(recording ? "Press the new shortcut, or Esc to keep this one." : "Click the keys to change them.")
                .type(.small)
                .foregroundStyle(Color.ink2)
        }
    }
}

/// The menu bar and reminder choices, in a group like Settings.
private struct OnboardingChoices: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 0) {
            row("Show Dayleaf in the menu bar", detail: "For quick entries and locking.",
                isOn: Binding(get: { model.settings.showMenuBarItem }, set: { model.settings.showMenuBarItem = $0 }))
            Hairline().padding(.leading, DS.Space.l)
            row("Remind me to write each evening",
                detail: "At 9:00 PM. Dayleaf asks to send notifications only if you turn this on.",
                isOn: Binding(get: { model.settings.reminderEnabled }, set: { on in
                    if on {
                        Task { model.settings.reminderEnabled = await Reminders.enable(minutes: model.settings.reminderMinutes) }
                    } else {
                        Reminders.disable()
                        model.settings.reminderEnabled = false
                    }
                }))
        }
        .background(Color.well, in: RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous))
        .frame(maxWidth: 520, alignment: .leading)
    }

    private func row(_ title: String, detail: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            VStack(alignment: .leading, spacing: DS.Space.xxs) {
                Text(title).type(.ui).foregroundStyle(Color.ink)
                Text(detail).type(.small).foregroundStyle(Color.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .toggleStyle(LeafSwitchStyle())
        .padding(.horizontal, DS.Space.l)
        .padding(.vertical, DS.Space.m)
    }
}

/// A few keys worth knowing, each with its key caps.
private struct OnboardingKeyList: View {
    let rows: [(String, [String])]

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.m) {
            ForEach(rows, id: \.0) { row in
                HStack(spacing: DS.Space.m) {
                    KeyCaps(keys: row.1)
                        .frame(width: 72, alignment: .leading)
                    Text(row.0).type(.ui).foregroundStyle(Color.ink)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(row.0), \(row.1.joined(separator: " "))")
            }
        }
    }
}
