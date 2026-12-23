#if DEBUG
import AppKit
import DayleafCore
import MaclovingKit
import MaclovingOnboarding
import SwiftUI

/// Debug only: renders every main screen of the fixture journal to PNG files, in light and dark, at a normal and
/// the smallest window size, for the design review. Run with
/// `-DayleafFixtures -DayleafSnapshots <folder>` (see script/snapshots.sh). Draws the app's own windows offscreen;
/// it never posts input events.
@MainActor
enum SnapshotRunner {
    static func run(model: AppModel, to folder: URL) async {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        await pause(1.0)
        let window = DebugWindow.make(model: model)
        let sizes: [(String, NSSize)] = [("normal", NSSize(width: 1180, height: 780)), ("small", NSSize(width: 760, height: 520))]
        for (sizeName, size) in sizes {
            window.setContentSize(size)
            for (label, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
                window.appearance = NSAppearance(named: appearance)
                for place in [Place.today, .timeline, .calendar, .year, .starred, .onThisDay, .search] {
                    if sizeName == "small", ![.today, .year, .search].contains(place) { continue }
                    model.go(to: place)
                    if place == .search {
                        model.query = SearchQuery(text: "river")
                        model.refreshSearch()
                    }
                    if place == .timeline || place == .starred, let first = model.listedSummaries.first(where: { $0.photoCount > 0 }) ?? model.listedSummaries.first {
                        model.open(first.id)
                    }
                    await pause(1.2)
                    capture(window, to: folder.appendingPathComponent("main-\(place.rawValue)-\(sizeName)-\(label).png"))
                }
                model.query = SearchQuery()
            }
        }
        window.setContentSize(sizes[0].1)

        // An empty page with templates and the day's prompt.
        for (label, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            window.appearance = NSAppearance(named: appearance)
            model.go(to: .today)
            model.newDraft(on: .today)
            await pause(1)
            capture(window, to: folder.appendingPathComponent("main-empty-page-\(label).png"))
        }

        // First run: choosing a passphrase.
        let setupModel = AppModel(settings: model.settings, root: FileManager.default.temporaryDirectory.appendingPathComponent("DayleafSetupPreview"))
        let setup = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1180, height: 780),
                             styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        setup.isReleasedWhenClosed = false
        setup.titlebarAppearsTransparent = true
        setup.titleVisibility = .hidden
        setup.contentView = NSHostingView(rootView: ZStack { Color.paper.ignoresSafeArea(); SetupView() }.environment(setupModel))
        setup.alphaValue = 0.01
        setup.orderFront(nil)
        for (label, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            setup.appearance = NSAppearance(named: appearance)
            await pause(0.8)
            capture(setup, to: folder.appendingPathComponent("setup-passphrase-\(label).png"))
        }
        setup.close()

        // Settings.
        let settings = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 720, height: 500), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        settings.isReleasedWhenClosed = false
        settings.title = "Settings"
        settings.contentView = NSHostingView(rootView: SettingsView().environment(model))
        settings.alphaValue = 0.01
        settings.orderFront(nil)
        for (label, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            settings.appearance = NSAppearance(named: appearance)
            await pause(0.8)
            capture(settings, to: folder.appendingPathComponent("settings-general-\(label).png"))
        }
        settings.close()

        // The quick entry panel, unlocked and locked.
        QuickEntryController.shared.state.text = "Coffee with Sam by the river. We talked about the studio move."
        QuickEntryController.shared.show()
        await pause(0.8)
        if let panel = NSApp.windows.first(where: { $0 is QuickPanel }) {
            for (label, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
                panel.appearance = NSAppearance(named: appearance)
                await pause(0.6)
                capture(panel, to: folder.appendingPathComponent("quick-entry-\(label).png"))
            }
        }

        // Locked.
        await model.lock()
        for (label, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            window.appearance = NSAppearance(named: appearance)
            await pause(0.8)
            capture(window, to: folder.appendingPathComponent("lock-\(label).png"))
            if let panel = NSApp.windows.first(where: { $0 is QuickPanel }) {
                panel.appearance = NSAppearance(named: appearance)
                await pause(0.5)
                capture(panel, to: folder.appendingPathComponent("quick-entry-locked-\(label).png"))
            }
        }
        QuickEntryController.shared.close()

        if ProcessInfo.processInfo.arguments.contains("-DayleafSnapshotOnboarding") {
            do {
                let files = try MaclovingOnboarding.writeSnapshots(style: Onboarding.style, to: folder.appendingPathComponent("onboarding")) {
                    Onboarding.pages(model: model)
                }
                FileHandle.standardError.write(Data("Onboarding snapshots: \(files.count)\n".utf8))
            } catch {
                FileHandle.standardError.write(Data("Onboarding snapshots failed: \(error)\n".utf8))
            }
        }
        quit()
    }

    /// Terminates on the next turn of the run loop, so the app's save-before-quit task can run.
    static func quit() {
        DispatchQueue.main.async { NSApp.terminate(nil) }
    }

    static func pause(_ seconds: Double) async {
        try? await Task.sleep(for: .seconds(seconds))
    }

    static func capture(_ window: NSWindow, to url: URL) {
        guard let view = window.contentView?.superview ?? window.contentView else { return }
        view.layoutSubtreeIfNeeded()
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }
}

/// Debug only: the release listing renders, run with `-DayleafFixtures -DayleafListingShots <folder>`. Draws the main
/// window (at listing size) and the first-run onboarding pages into windows placed off every screen that ignore the
/// mouse. The app runs as an accessory with no main window and no menu bar item, and never activates, so it can run
/// while someone is using the Mac.
@MainActor
enum ListingRunner {
    static var folder: URL? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "-DayleafListingShots"), index + 1 < arguments.count else { return nil }
        return URL(fileURLWithPath: arguments[index + 1])
    }

    static var isActive: Bool { folder != nil }

    static func run(model: AppModel, to folder: URL) async {
        let main = folder.appendingPathComponent("main")
        let onboarding = folder.appendingPathComponent("onboarding")
        try? FileManager.default.createDirectory(at: main, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: onboarding, withIntermediateDirectories: true)
        await SnapshotRunner.pause(1.0)

        let window = hidden(DebugWindow.make(model: model), size: NSSize(width: 1440, height: 900))
        for (label, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            window.appearance = NSAppearance(named: appearance)
            for place in [Place.today, .timeline, .calendar, .year, .onThisDay, .search] {
                model.go(to: place)
                if place == .search {
                    model.query = SearchQuery(text: "river")
                    model.refreshSearch()
                }
                // A photo entry without the fixture's web link, so no other site's address is in a listing image.
                if place == .timeline, let first = model.listedSummaries.first(where: {
                    $0.photoCount > 0 && !$0.snippet.localizedCaseInsensitiveContains("pressed flowers")
                }) ?? model.listedSummaries.first {
                    model.open(first.id)
                }
                await SnapshotRunner.pause(1.4)
                SnapshotRunner.capture(window, to: main.appendingPathComponent("\(place.rawValue)-\(label).png"))
            }
            model.query = SearchQuery()
        }
        window.close()

        // Onboarding as a new person sees it: a fresh, empty journal folder, so the last page leads to the passphrase.
        let firstRun = AppModel(settings: model.settings, root: FileManager.default.temporaryDirectory
            .appendingPathComponent("DayleafListingFirstRun-\(UUID().uuidString)"))
        await firstRun.start()
        let pages = Onboarding.pages(model: firstRun)
        for (index, _) in pages.enumerated() {
            for (label, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
                let flow = OnboardingFlow(pages: pages, startAt: index)
                let page = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 500),
                                    styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
                page.titlebarAppearsTransparent = true
                page.titleVisibility = NSWindow.TitleVisibility.hidden
                page.title = MaclovingOnboarding.welcomeTitle
                page.isReleasedWhenClosed = false
                page.standardWindowButton(.miniaturizeButton)?.isHidden = true
                page.standardWindowButton(.zoomButton)?.isHidden = true
                page.backgroundColor = DS.Palette.page
                page.contentView = NSHostingView(rootView: MaclovingOnboardingView(flow: flow, style: Onboarding.style))
                page.appearance = NSAppearance(named: appearance)
                _ = hidden(page, size: nil)
                await SnapshotRunner.pause(1.8)
                SnapshotRunner.capture(page, to: onboarding.appendingPathComponent("\(index + 1)-\(label).png"))
                page.close()
            }
        }
        // Settings, every category, and the lock screen.
        for (label, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            let settings = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 720, height: 520),
                                    styleMask: [.titled, .closable], backing: .buffered, defer: false)
            settings.isReleasedWhenClosed = false
            settings.contentView = NSHostingView(rootView: SettingsView().environment(model))
            settings.appearance = NSAppearance(named: appearance)
            _ = hidden(settings, size: nil)
            await SnapshotRunner.pause(1.2)
            SnapshotRunner.capture(settings, to: main.appendingPathComponent("settings-\(label).png"))
            settings.close()
        }
        await model.lock()
        let lockWindow = hidden(DebugWindow.make(model: model), size: NSSize(width: 1180, height: 760))
        for (label, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            lockWindow.appearance = NSAppearance(named: appearance)
            await SnapshotRunner.pause(1.0)
            SnapshotRunner.capture(lockWindow, to: main.appendingPathComponent("lock-\(label).png"))
        }
        lockWindow.close()
        FileHandle.standardError.write(Data("Listing shots done: \(pages.count) onboarding pages\n".utf8))
        SnapshotRunner.quit()
    }

    /// Moves a window off every screen, makes it ignore the mouse and orders it in without making it key.
    @discardableResult
    static func hidden(_ window: NSWindow, size: NSSize?) -> NSWindow {
        if let size { window.setContentSize(size) }
        window.ignoresMouseEvents = true
        window.alphaValue = 0.01
        let far = NSScreen.screens.map(\.frame).reduce(NSRect.zero) { $0.union($1) }
        window.setFrameOrigin(NSPoint(x: far.maxX + 4000, y: far.maxY + 4000))
        window.orderFront(nil)
        return window
    }
}

/// A window like the main one, nearly transparent and never activated, so Debug runs don't depend on the app
/// being frontmost or take focus from the person at the Mac.
@MainActor
enum DebugWindow {
    static weak var current: NSWindow?

    static func make(model: AppModel) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1180, height: 780),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.title = "Dayleaf"
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: RootView()
            .environment(model)
            .environmentObject(Macloving(appSlug: "dayleaf")))
        window.alphaValue = 0.01
        window.orderFront(nil)
        for other in NSApp.windows where other !== window && other.identifier?.rawValue.hasPrefix("main") == true { other.orderOut(nil) }
        current = window
        return window
    }
}
#endif
