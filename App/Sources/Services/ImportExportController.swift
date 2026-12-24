import AppKit
import DayleafCore

/// File › Import and File › Export: panels, the unencrypted-export warning, progress and results.
@MainActor
enum ImportExportController {
    enum ExportKind { case markdown, json }

    static func export(_ kind: ExportKind, model: AppModel) {
        guard model.isOpen, let library = model.library, model.job == nil else { return }
        let alert = NSAlert()
        alert.messageText = "Exported files are not encrypted"
        alert.informativeText = "Anyone who can open the folder you choose can read these entries. Keep the export somewhere private, and delete it when you no longer need it."
        alert.addButton(withTitle: "Choose Folder…")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Export Here"
        panel.message = "Dayleaf makes a new folder here with your entries\(model.journalFilter == nil ? "" : " in \(model.journal(model.journalFilter)?.name ?? "this journal")")."
        guard panel.runModal() == .OK, let destination = panel.url else { return }
        let contents = model.contents
        let journal = model.journalFilter
        let job = JobState(title: "Exporting")
        model.job = job
        job.task = Task {
            EditorBridge.current?.flush()
            await model.document?.saveNow()
            let accessing = destination.startAccessingSecurityScopedResource()
            defer { if accessing { destination.stopAccessingSecurityScopedResource() } }
            do {
                var (entries, unreadable) = try await library.readAllEntries()
                if let journal { entries = entries.filter { $0.journalID == journal } }
                let report: @Sendable (Double) -> Void = { value in Task { @MainActor in job.fraction = value } }
                let result = switch kind {
                case .markdown: try await library.exportMarkdown(entries, contents: contents, to: destination, progress: report)
                case .json: try await library.exportJSON(entries, contents: contents, to: destination, progress: report)
                }
                model.notice = "Exported \(result.entryCount) entries and \(result.attachmentCount) attachments."
                    + (result.problems.isEmpty ? "" : " \(result.problems.count) couldn’t be read.")
                    + (unreadable == 0 ? "" : " \(unreadable) \(unreadable == 1 ? "entry" : "entries") couldn’t be read and \(unreadable == 1 ? "is" : "are") not in the export.")
                NSWorkspace.shared.activateFileViewerSelecting([result.folder])
            } catch is CancellationError {
                model.notice = "Export cancelled. The files already written are in the export folder."
            } catch {
                model.notice = "The export couldn’t be finished. Check that the folder can be written to."
            }
            model.job = nil
        }
    }

    enum ImportKind { case dayOne, folder }

    static func importFiles(_ kind: ImportKind, model: AppModel) {
        guard model.isOpen, let library = model.library, model.job == nil else { return }
        let panel = NSOpenPanel()
        switch kind {
        case .dayOne:
            panel.canChooseFiles = true
            panel.canChooseDirectories = true
            panel.allowedContentTypes = [.zip, .folder]
            panel.message = "Choose the Day One export (.zip) or the folder you unzipped it to."
        case .folder:
            panel.canChooseFiles = false
            panel.canChooseDirectories = true
            panel.message = "Choose a folder of Markdown or text files. Each file becomes an entry."
        }
        panel.prompt = "Import"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let contents = model.contents
        let fallback = model.journalFilter ?? model.defaultJournalID
        let job = JobState(title: "Importing")
        model.job = job
        job.task = Task {
            let accessing = url.startAccessingSecurityScopedResource()
            defer { if accessing { url.stopAccessingSecurityScopedResource() } }
            do {
                let plan = try await Task.detached(priority: .userInitiated) {
                    switch kind {
                    case .dayOne: try DayOneImporter.plan(from: url)
                    case .folder: try MarkdownFolderImporter.plan(from: url)
                    }
                }.value
                let report: @Sendable (Double) -> Void = { value in Task { @MainActor in job.fraction = value } }
                let result = try await library.importPlan(plan, contents: contents, fallbackJournal: fallback, progress: report)
                model.contents = result.contents
                await model.reloadIndex()
                var message = "Imported \(result.entriesAdded) entries"
                if result.attachmentsAdded > 0 { message += " and \(result.attachmentsAdded) attachments" }
                message += "."
                if result.entriesSkippedAsDuplicates > 0 { message += " \(result.entriesSkippedAsDuplicates) were already here." }
                if !result.problems.isEmpty { message += " \(result.problems.count) items couldn’t be read." }
                model.notice = message
                model.go(to: .timeline)
            } catch is CancellationError {
                // Journals made for the entries imported so far.
                if let saved = try? await library.loadContents() { model.contents = saved }
                await model.reloadIndex()
                model.notice = "Import stopped. Entries already imported are kept."
            } catch ImportError.nothingFound {
                model.notice = kind == .dayOne ? "That isn’t a Day One JSON export. In Day One, choose File › Export › JSON."
                    : "No Markdown or text files were found in that folder."
            } catch ZipReader.ZipError.unsupported(let what) {
                model.notice = "This archive uses \(what), which Dayleaf can’t read. Unzip it in Finder and import the folder."
            } catch {
                // Whatever was added before the problem is listed.
                if let saved = try? await library.loadContents() { model.contents = saved }
                await model.reloadIndex()
                model.notice = "The import couldn’t be read."
            }
            model.job = nil
        }
    }
}

extension AppModel {
    /// Re-reads the index from the entry files (after an import).
    func reloadIndex() async {
        guard let library else { return }
        let current = IndexFile(version: IndexFile.currentVersion, entries: Array(items.values))
        if let (index, _, _) = try? await library.refreshIndex(current) {
            replaceIndex(Self.merged(index.entries, with: items, since: current.entries))
            await saveIndexNow()
        }
    }
}
