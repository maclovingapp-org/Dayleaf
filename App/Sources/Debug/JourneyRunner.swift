#if DEBUG
import AppKit
import DayleafCore
import PDFKit
import SwiftUI

/// Debug only: runs the brief's acceptance journeys inside the real app, through the same code paths as the
/// interface (the editor's text view, autosave, the library, lock and unlock, import, export, printing), without
/// posting input events. Each step writes a line to a report file. Uses its own library in the app's temporary
/// folder, never the real journal.
///
///   -DayleafJourney write   first launch: create a journal and write entries with formatting and photos
///   -DayleafJourney verify  second launch: everything written is there after quitting and relaunching
///   -DayleafJourney type    types into a new entry character by character until killed (force-quit test)
///   -DayleafJourney typed   after the force quit: compare what was saved with what was typed
@MainActor
enum JourneyRunner {
    static let passphrase = "journey test passphrase"
    static var folder: URL { FileManager.default.temporaryDirectory.appendingPathComponent("DayleafJourney", isDirectory: true) }
    static var root: URL { folder.appendingPathComponent("Library", isDirectory: true) }
    static var reportURL: URL { folder.appendingPathComponent("report.txt") }
    static var typedURL: URL { folder.appendingPathComponent("typed.txt") }

    static var mode: String? {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-DayleafJourney"), i + 1 < args.count else { return nil }
        return args[i + 1]
    }

    static func report(_ line: String) {
        let text = "[\(Date().formatted(.iso8601))] \(line)\n"
        if let handle = try? FileHandle(forWritingTo: reportURL) {
            handle.seekToEndOfFile()
            handle.write(Data(text.utf8))
            try? handle.close()
        } else {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try? Data(text.utf8).write(to: reportURL)
        }
    }

    static func check(_ condition: Bool, _ what: String) {
        report((condition ? "PASS " : "FAIL ") + what)
    }

    static func run(model: AppModel, mode: String) async {
        _ = DebugWindow.make(model: model)
        switch mode {
        case "write": await write(model: model)
        case "verify": await verify(model: model)
        case "type": await type(model: model)
        case "typed": await typed(model: model)
        case "launch": break // stays locked: measures launch to the passphrase field
        case "idle": await model.unlock(passphrase: passphrase) // stays open: idle CPU and memory
        default: report("Unknown journey \(mode)")
        }
    }

    /// Waits until the editor for the open document is on screen.
    static func editor(for model: AppModel) async -> MarkdownTextView? {
        for _ in 0..<50 {
            if let coordinator = EditorBridge.current, coordinator.document === model.document, let view = coordinator.textView {
                return view
            }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return nil
    }

    static func typeText(_ text: String, into view: MarkdownTextView, perCharacter: Duration = .milliseconds(4)) async {
        for ch in text {
            if ch == "\n" {
                view.insertNewline(nil)
            } else {
                view.insertText(String(ch), replacementRange: view.selectedRange())
            }
            try? await Task.sleep(for: perCharacter)
        }
    }

    // MARK: Journey 1, first half

    static func write(model: AppModel) async {
        try? FileManager.default.removeItem(at: folder)
        report("Journey 1: write entries with formatting and photos across days and journals")
        do {
            _ = try await model.createLibrary(passphrase: passphrase)
            await model.finishSetup()
        } catch {
            report("FAIL create library: \(error)")
            return quit()
        }
        let work = model.addJournal(name: "Work", color: .river)
        let travel = model.addJournal(name: "Travel", color: .clay)
        let photo = folder.appendingPathComponent("harbour.jpg")
        try? FixturePhotos.jpeg(number: 3).write(to: photo)
        let plan: [(DayKey, UUID?, String, Bool)] = [
            (.today, nil, "# Market morning\nBought **figs** and *walnuts*.\n- [ ] Return the books\n- [x] Post the card\n> A quote to keep\nSee [the market](https://example.com).", true),
            (DayKey.today.adding(days: -1), work.id, "## Planning\n1. Draft\n2. Review", false),
            (DayKey.today.adding(days: -365), travel.id, "Harbour town, a year ago today.", true),
        ]
        for (day, journal, text, withPhoto) in plan {
            model.go(to: .calendar)
            model.newDraft(on: day, journal: journal)
            guard let view = await editor(for: model) else { report("FAIL editor did not appear"); return quit() }
            await typeText(text, into: view)
            if withPhoto, let coordinator = EditorBridge.current {
                coordinator.insert(urls: [photo], data: [], at: (view.string as NSString).length)
                try? await Task.sleep(for: .seconds(1))
            }
            model.document?.entry.tags = ["journey"]
            model.document?.markChanged()
            try? await Task.sleep(for: .seconds(1.2))
        }
        await model.document?.saveNow()
        let entries = model.summaries
        check(entries.count == 3, "three entries saved (found \(entries.count))")
        check(entries.filter { $0.photoCount == 1 }.count == 2, "two entries have a photo")
        check(Set(entries.map(\.journalID)).count == 3, "entries are in three journals")
        report("Quitting to relaunch")
        quit()
    }

    // MARK: Journey 1 second half, and journeys 2, 3 and 5

    static func verify(model: AppModel) async {
        report("Journey 1: relaunch and check everything is there")
        guard let library = model.library else { report("FAIL no library"); return quit() }
        await model.unlock(passphrase: passphrase)
        check(model.isOpen, "unlocked with the passphrase after relaunch")
        let all = (try? await library.allEntries()) ?? []
        check(all.count == 3, "three entries after relaunch (found \(all.count))")
        let market = all.first { $0.body.contains("Market morning") }
        check(market?.body.contains("Bought **figs** and *walnuts*.") == true, "formatting kept as Markdown")
        check(market?.body.contains("- [x] Post the card") == true, "checklist kept")
        check(market?.referencedAttachments.count == 1, "photo still referenced")
        if let id = market?.referencedAttachments.first?.id {
            let data = try? await library.loadAttachment(id: id)
            check(data.flatMap { NSImage(data: $0) } != nil, "photo decrypts to an image")
        }
        check(model.contents.journals.count == 3, "three journals with their colours")

        report("Journey 5: search, filters, on this day, printing, accessibility")
        model.go(to: .search)
        model.query = SearchQuery(text: "walnut")
        model.refreshSearch()
        try? await Task.sleep(for: .milliseconds(800))
        check(model.searchResults.count == 1, "search finds a word prefix (walnut)")
        model.query = SearchQuery(text: "", tags: ["journey"], photosOnly: true)
        model.refreshSearch()
        try? await Task.sleep(for: .milliseconds(600))
        check(model.searchResults.count == 2, "tag and has-photos filters")
        model.query = SearchQuery(from: .today, to: .today)
        model.refreshSearch()
        try? await Task.sleep(for: .milliseconds(600))
        check(model.searchResults.count == 1, "date range filter")
        let onThisDay = WritingDays.onThisDay(.today, in: model.summaries)
        check(onThisDay.first?.year == DayKey.today.year - 1, "On this day shows last year's entry")
        let pdf = folder.appendingPathComponent("print.pdf")
        let printed = PrintController.writePDF(all, journals: model.contents.journals, images: [:], to: pdf)
        let pages = PDFDocument(url: pdf)?.pageCount ?? 0
        check(printed && pages >= 1, "printing a date range makes a typeset PDF (\(pages) pages)")
        let pdfText = PDFDocument(url: pdf)?.string ?? ""
        check(pdfText.contains("Bought figs and walnuts.") && !pdfText.contains("**"), "printed text is typeset, without Markdown markers")
        auditAccessibility()

        report("Journey 3: import a Day One export, export everything to Markdown, compare")
        let fixture = folder.appendingPathComponent("DayOneExport.zip")
        if FileManager.default.fileExists(atPath: fixture.path) {
            do {
                let plan = try DayOneImporter.plan(from: fixture)
                let result = try await library.importPlan(plan, contents: model.contents, fallbackJournal: model.defaultJournalID) { _ in }
                model.contents = result.contents
                await model.reloadIndex()
                check(result.entriesAdded == 3 && result.attachmentsAdded == 1, "Day One import added 3 entries and 1 photo")
                let exportFolder = folder.appendingPathComponent("Export", isDirectory: true)
                try? FileManager.default.createDirectory(at: exportFolder, withIntermediateDirectories: true)
                let entries = try await library.allEntries()
                let export = try await library.exportMarkdown(entries, contents: model.contents, to: exportFolder) { _ in }
                check(export.entryCount == 6, "exported all 6 entries to Markdown")
                let back = try MarkdownFolderImporter.plan(from: export.folder)
                let original = Set(entries.map { MarkdownText.plainText(of: $0.body) })
                let roundTrip = Set(back.entries.map { MarkdownText.plainText(of: $0.entry.body) })
                check(original == roundTrip, "Markdown export reads back with the same text")
            } catch {
                report("FAIL import/export: \(error)")
            }
        } else {
            report("SKIP Day One fixture not copied in (script/journeys.sh copies it)")
        }

        report("Journey 2: lock, unlock, change passphrase, recovery key")
        await model.lock()
        check(model.phase == .locked && model.summaries.isEmpty, "locking clears the journal from memory")
        await model.unlock(passphrase: "wrong passphrase")
        check(model.phase == .locked && model.unlockError != nil, "a wrong passphrase is refused")
        await model.unlock(passphrase: passphrase)
        check(model.isOpen, "the right passphrase opens it")
        do {
            try await library.changePassphrase(to: "a brand new passphrase")
            await model.lock()
            await model.unlock(passphrase: passphrase)
            check(!model.isOpen, "the old passphrase stops working after a change")
            await model.unlock(passphrase: "a brand new passphrase")
            check(model.isOpen, "the new passphrase works")
            let recovery = try await library.regenerateRecoveryKey()
            await model.lock()
            let ok = await model.unlock(recoveryKey: recovery, newPassphrase: passphrase)
            check(ok && model.isOpen, "the recovery key opens it and sets a new passphrase")
        } catch {
            report("FAIL passphrase change: \(error)")
        }
        let quickOK = await lockedQuickNote(model: model)
        check(quickOK, "a quick note written while locked joins the journal on unlock")
        report("Touch ID: needs a person at the Mac")
        report("Done")
        quit()
    }

    static func lockedQuickNote(model: AppModel) async -> Bool {
        await model.lock()
        let saved = await model.saveQuickNote("Written while locked", journal: nil)
        await model.unlock(passphrase: passphrase)
        try? await Task.sleep(for: .seconds(2))
        return saved && model.summaries.contains { $0.title == "Written while locked" }
    }

    /// SwiftUI builds its accessibility tree only for a real accessibility client (VoiceOver, Accessibility
    /// Inspector), which needs the Accessibility permission; an in-process walk can't see it.
    static func auditAccessibility() {
        report("SKIP VoiceOver walk-through: needs VoiceOver or Accessibility Inspector with a person")
    }

    // MARK: Journey 4: force quit while typing

    static func type(model: AppModel) async {
        try? FileManager.default.removeItem(at: folder)
        do {
            _ = try await model.createLibrary(passphrase: passphrase)
            await model.finishSetup()
        } catch {
            report("FAIL create library")
            return
        }
        model.newDraft(on: .today)
        guard let view = await editor(for: model) else { report("FAIL editor did not appear"); return }
        report("Journey 4: typing until force quit")
        var typed = ""
        let sentence = "The light on the river was silver this morning. "
        while true {
            for ch in sentence {
                view.insertText(String(ch), replacementRange: view.selectedRange())
                typed.append(ch)
                // What has been typed so far, with the time, so the check can compare after the kill.
                try? Data("\(Date().timeIntervalSince1970)\n\(typed)".utf8).write(to: typedURL)
                try? await Task.sleep(for: .milliseconds(70))
            }
        }
    }

    static func typed(model: AppModel) async {
        await model.unlock(passphrase: passphrase)
        guard let raw = try? String(contentsOf: typedURL, encoding: .utf8),
              let newline = raw.firstIndex(of: "\n"), let killedAt = Double(raw[..<newline]) else {
            report("FAIL no typing record")
            return quit()
        }
        let typed = String(raw[raw.index(after: newline)...])
        let saved = (try? await model.library?.allEntries())?.first?.body ?? ""
        let lost = typed.count - saved.count
        // Characters typed in the last second before the kill (about 14 at this speed) may be lost; nothing else.
        let charactersPerSecond = 1000.0 / 70.0
        check(typed.hasPrefix(saved), "what was saved is exactly the start of what was typed")
        check(Double(lost) <= charactersPerSecond * 1.0 + 1, "lost \(lost) characters, at most the last second (typed \(typed.count), saved \(saved.count))")
        _ = killedAt
        quit()
    }

    static func quit() {
        DispatchQueue.main.async { NSApp.terminate(nil) }
    }
}
#endif
