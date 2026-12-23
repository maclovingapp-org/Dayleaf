import AppKit
import DayleafCore
import SwiftUI

/// Every command in the menu bar, with its shortcut.
struct DayleafCommands: Commands {
    let model: AppModel
    @Environment(\.openWindow) private var openWindow

    private func sendToEditor(_ action: Selector) {
        NSApp.sendAction(action, to: nil, from: nil)
    }

    var body: some Commands {
        CommandGroup(after: .appSettings) {
            Button("Lock Dayleaf") { Task { await model.lock() } }
                .keyboardShortcut("l", modifiers: [.command, .shift])
                .disabled(!model.isOpen)
        }

        CommandGroup(replacing: .newItem) {
            Button("New Entry") {
                openWindow(id: "main")
                model.newEntry()
            }
            .keyboardShortcut("n")
            .disabled(!model.isOpen)
            Menu("New Entry in Journal") {
                ForEach(model.contents.journals) { journal in
                    Button(journal.name) { model.newEntry(journal: journal.id) }
                }
            }
            .disabled(!model.isOpen)
            Button("Quick Entry") { QuickEntryController.shared.show() }
            Divider()
            Menu("Import") {
                Button("Day One Export…") { ImportExportController.importFiles(.dayOne, model: model) }
                Button("Markdown or Text Folder…") { ImportExportController.importFiles(.folder, model: model) }
            }
            .disabled(!model.isOpen || model.job != nil)
            Menu("Export") {
                Button("Markdown Folder…") { ImportExportController.export(.markdown, model: model) }
                Button("JSON…") { ImportExportController.export(.json, model: model) }
                Divider()
                Button("This Entry as PDF…") {
                    if let entry = model.document?.entry { PrintController.printEntries([entry], model: model, asPDF: true) }
                }
                .disabled(model.document == nil || model.document?.entry.isEmpty == true)
                Button("Date Range as PDF…") {
                    PrintRangeMode.asPDF = true
                    model.showingPrintRange = true
                }
            }
            .disabled(!model.isOpen || model.job != nil)
        }

        CommandGroup(replacing: .printItem) {
            Button("Print Entry…") {
                if let entry = model.document?.entry { PrintController.printEntries([entry], model: model) }
            }
            .keyboardShortcut("p")
            .disabled(!model.isOpen || model.document == nil || model.document?.entry.isEmpty == true)
            Button("Print Date Range…") {
                PrintRangeMode.asPDF = false
                model.showingPrintRange = true
            }
            .keyboardShortcut("p", modifiers: [.command, .option])
            .disabled(!model.isOpen)
        }

        CommandGroup(after: .textEditing) {
            Divider()
            Button("Find in Entry…") {
                let item = NSMenuItem()
                item.tag = NSTextFinder.Action.showFindInterface.rawValue
                NSApp.sendAction(#selector(NSTextView.performTextFinderAction(_:)), to: nil, from: item)
            }
            .keyboardShortcut("f", modifiers: [.command, .option])
        }

        CommandMenu("Format") {
            Button("Bold") { sendToEditor(#selector(MarkdownTextView.toggleBoldface(_:))) }.keyboardShortcut("b")
            Button("Italic") { sendToEditor(#selector(MarkdownTextView.toggleItalics(_:))) }.keyboardShortcut("i")
            Button("Strikethrough") { sendToEditor(#selector(MarkdownTextView.toggleStrikethrough(_:))) }
                .keyboardShortcut("x", modifiers: [.command, .shift])
            Button("Link…") { sendToEditor(#selector(MarkdownTextView.insertMarkdownLink(_:))) }.keyboardShortcut("k")
            Divider()
            Button("Heading 1") { sendToEditor(#selector(MarkdownTextView.makeHeading1(_:))) }.keyboardShortcut("1", modifiers: [.command, .option])
            Button("Heading 2") { sendToEditor(#selector(MarkdownTextView.makeHeading2(_:))) }.keyboardShortcut("2", modifiers: [.command, .option])
            Button("Heading 3") { sendToEditor(#selector(MarkdownTextView.makeHeading3(_:))) }.keyboardShortcut("3", modifiers: [.command, .option])
            Button("Body Text") { sendToEditor(#selector(MarkdownTextView.makeBodyText(_:))) }.keyboardShortcut("0", modifiers: [.command, .option])
            Divider()
            Button("Bulleted List") { sendToEditor(#selector(MarkdownTextView.toggleBulletedList(_:))) }.keyboardShortcut("8", modifiers: [.command, .shift])
            Button("Numbered List") { sendToEditor(#selector(MarkdownTextView.toggleNumberedList(_:))) }.keyboardShortcut("7", modifiers: [.command, .shift])
            Button("Checklist") { sendToEditor(#selector(MarkdownTextView.toggleChecklist(_:))) }.keyboardShortcut("9", modifiers: [.command, .shift])
            Button("Mark Checklist Item Done") { sendToEditor(#selector(MarkdownTextView.toggleChecklistItem(_:))) }.keyboardShortcut(.return, modifiers: [.command, .option])
            Button("Quote") { sendToEditor(#selector(MarkdownTextView.toggleQuote(_:))) }.keyboardShortcut("'", modifiers: .command)
            Divider()
            Button("Insert Photo or File…") { EditorBridge.current?.chooseFiles() }
                .keyboardShortcut("a", modifiers: [.command, .shift])
                .disabled(!model.isOpen || model.document == nil)
            Menu("Insert Template") {
                ForEach(model.contents.templates) { template in
                    Button(template.name) {
                        guard let document = model.document else { return }
                        let body = document.entry.body.isEmpty ? template.body : document.entry.body + "\n\n" + template.body
                        document.replaceBody(body)
                    }
                }
            }
            .disabled(!model.isOpen || model.document == nil)
        }

        CommandMenu("Entry") {
            Button(model.document?.entry.starred == true ? "Remove Star" : "Star") {
                guard let document = model.document else { return }
                document.entry.starred.toggle()
                document.markChanged()
            }
            .keyboardShortcut("d")
            .disabled(model.document == nil)
            Menu("Move to Journal") {
                ForEach(model.contents.journals) { journal in
                    Button(journal.name) {
                        guard let document = model.document else { return }
                        document.entry.journalID = journal.id
                        document.markChanged()
                    }
                }
            }
            .disabled(model.document == nil)
            Button("Version History…") { model.showingVersionHistory = true }
                .keyboardShortcut("h", modifiers: [.command, .control])
                .disabled(model.document == nil || model.document?.isDraft == true)
            Divider()
            Button("Previous Entry") { model.selectAdjacentEntry(-1) }
                .keyboardShortcut(.upArrow, modifiers: [.command, .option])
                .disabled(!model.isOpen)
            Button("Next Entry") { model.selectAdjacentEntry(1) }
                .keyboardShortcut(.downArrow, modifiers: [.command, .option])
                .disabled(!model.isOpen)
            Divider()
            Button("Delete Entry…") { model.showingDeleteConfirmation = true }
                .keyboardShortcut(.delete, modifiers: .command)
                .disabled(model.document == nil)
        }

        CommandMenu("Go") {
            Group {
            Button("Today") { model.go(to: .today) }.keyboardShortcut("t")
            Button("Timeline") { model.go(to: .timeline) }.keyboardShortcut("1")
            Button("Calendar") { model.go(to: .calendar) }.keyboardShortcut("2")
            Button("Year") { model.go(to: .year) }.keyboardShortcut("3")
            Button("Starred") { model.go(to: .starred) }.keyboardShortcut("4")
            Button("On This Day") { model.go(to: .onThisDay) }.keyboardShortcut("5")
            Button("Search") { model.go(to: .search); model.searchFocusRequest += 1 }.keyboardShortcut("f")
            Divider()
            Button("Previous Day") { model.moveDay(by: -1) }.keyboardShortcut(.leftArrow, modifiers: [.command, .option])
            Button("Next Day") { model.moveDay(by: 1) }.keyboardShortcut(.rightArrow, modifiers: [.command, .option])
            Divider()
            Button("All Journals") { model.journalFilter = nil }.keyboardShortcut("0", modifiers: .control)
            ForEach(Array(model.contents.journals.prefix(9).enumerated()), id: \.element.id) { index, journal in
                Button(journal.name) { model.journalFilter = journal.id }
                    .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .control)
            }
            }
            .disabled(!model.isOpen)
        }

        // The sidebar is always visible, so there is no Show/Hide Sidebar item.
        CommandGroup(replacing: .sidebar) {}

        CommandGroup(after: .toolbar) {
            Button("Make Text Bigger") { model.settings.adjustText(by: 0.1) }.keyboardShortcut("+")
            Button("Make Text Smaller") { model.settings.adjustText(by: -0.1) }.keyboardShortcut("-")
            Button("Actual Size") { model.settings.textScale = 1 }.keyboardShortcut("0")
            Divider()
            Button("Recently Deleted…") { model.showingRecentlyDeleted = true }.disabled(!model.isOpen)
        }
    }
}
