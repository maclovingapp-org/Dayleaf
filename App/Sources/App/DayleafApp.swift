import AppKit
import DayleafCore
import MaclovingKit
import MaclovingOnboarding
import SwiftUI

@main
struct DayleafApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    /// The one Macloving object (About, updates, onboarding). Dayleaf is free and open source.
    @StateObject private var macloving = Macloving(appSlug: "dayleaf")

    init() {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-DayleafFixtures") {
            // Volatile: keeps Sparkle's first-run question out of fixture runs without changing saved settings.
            UserDefaults.standard.register(defaults: ["SUEnableAutomaticChecks": false])
        }
        #endif
    }

    var body: some Scene {
        let model = delegate.model
        Window("Dayleaf", id: "main") {
            RootView()
                .environment(model)
                .environmentObject(macloving)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1180, height: 780)
        .windowResizability(.contentMinSize)
        .defaultLaunchBehavior(AppDelegate.isRunningTests || AppDelegate.isListingRun ? .suppressed : .presented)
        .commands {
            MaclovingCommands(macloving: macloving)
            DayleafCommands(model: model)
            MaclovingOnboardingCommand(style: Onboarding.style) { Onboarding.pages(model: model) }
        }

        Settings {
            SettingsView()
                .environment(model)
        }

        MenuBarExtra(isInserted: Binding(get: { model.settings.showMenuBarItem && !AppDelegate.isListingRun }, set: { model.settings.showMenuBarItem = $0 })) {
            MenuBarMenu(model: model)
        } label: {
            Image(systemName: "leaf")
        }
    }
}

struct MenuBarMenu: View {
    let model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("Quick Entry") { QuickEntryController.shared.show() }
            .keyboardShortcut(KeyEquivalent(Character(model.settings.quickEntryShortcut.keyLabel.lowercased())),
                              modifiers: Onboarding.eventModifiers(model.settings.quickEntryShortcut))
        Button("Open Dayleaf") {
            openWindow(id: "main")
            NSApp.activate()
        }
        Divider()
        if model.isOpen {
            Button("Lock Dayleaf") { Task { await model.lock() } }
        }
        Button("Quit Dayleaf") { NSApp.terminate(nil) }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let settings = AppSettings()
    lazy var model: AppModel = {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-DayleafFixtures") {
            let root = FileManager.default.temporaryDirectory.appendingPathComponent("DayleafFixtures/Library", isDirectory: true)
            return AppModel(settings: settings, root: root, fixtureMode: true)
        }
        if JourneyRunner.mode != nil {
            return AppModel(settings: settings, root: JourneyRunner.root)
        }
        #endif
        return AppModel(settings: settings)
    }()

    /// True when the app hosts the unit tests: no windows, no activation, nothing started.
    static let isRunningTests = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        || ProcessInfo.processInfo.environment["XCTestBundlePath"] != nil

    /// True for the Debug listing render (`-DayleafListingShots`): no main window, no menu bar item, no activation.
    static var isListingRun: Bool {
        #if DEBUG
        ListingRunner.isActive
        #else
        false
        #endif
    }

    func applicationWillFinishLaunching(_ notification: Notification) {
        if Self.isRunningTests { NSApp.setActivationPolicy(.prohibited) }
        if Self.isListingRun { NSApp.setActivationPolicy(.accessory) }
        #if DEBUG
        // Fixture runs only: show the app in dark mode without changing the system setting.
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-DayleafFixtures") && arguments.contains("-DayleafDark") {
            NSApp.appearance = NSAppearance(named: .darkAqua)
        }
        #endif
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSWindow.allowsAutomaticWindowTabbing = false
        guard !Self.isRunningTests else { return }
        LockMonitor.shared.start(model: model)
        QuickEntryController.shared.configure(model: model)
        Task {
            await model.start()
            #if DEBUG
            if let mode = JourneyRunner.mode {
                await JourneyRunner.run(model: model, mode: mode)
                return
            }
            if let folder = ListingRunner.folder {
                await ListingRunner.run(model: model, to: folder)
                return
            }
            if let index = ProcessInfo.processInfo.arguments.firstIndex(of: "-DayleafSnapshots"),
               index + 1 < ProcessInfo.processInfo.arguments.count {
                await SnapshotRunner.run(model: model, to: URL(fileURLWithPath: ProcessInfo.processInfo.arguments[index + 1]))
                return
            }
            if model.isFixtureMode && !ProcessInfo.processInfo.arguments.contains("-DayleafShowOnboarding") { return }
            #endif
            Onboarding.showIfNeeded(model: model)
        }
        if settings.reminderEnabled {
            Task { _ = await Reminders.enable(minutes: settings.reminderMinutes) }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        // Dayleaf stays available for quick entry from the menu bar and the shortcut.
        !settings.showMenuBarItem
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        EditorBridge.current?.flush()
        if !model.saveBeforeQuit() {
            let alert = NSAlert()
            alert.alertStyle = .critical
            alert.messageText = "Your last changes aren’t saved"
            alert.informativeText = "Dayleaf couldn’t write them to the disk. Make some space or check the disk, then quit again. If you quit now, they are lost."
            alert.addButton(withTitle: "Don’t Quit")
            alert.addButton(withTitle: "Quit Anyway")
            if alert.runModal() == .alertFirstButtonReturn { return .terminateCancel }
        }
        TemporaryFiles.clear()
        return .terminateNow
    }

    func applicationWillResignActive(_ notification: Notification) {
        EditorBridge.current?.flush()
        Task { await model.document?.saveNow() }
    }
}
