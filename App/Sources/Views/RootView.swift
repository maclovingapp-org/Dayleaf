import DayleafCore
import MaclovingKit
import SwiftUI

/// The main window's content for every state: setup, locked, open, or a problem.
struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Group {
            switch model.phase {
            case .starting:
                FramedWindow { Color.clear }
            case .setup:
                FramedWindow { SetupView() }
            case .locked, .unlocking:
                FramedWindow { LockView() }
            case let .failed(message):
                FramedWindow { ProblemView(message: message) }
            case .open:
                MainView()
            }
        }
        .environment(\.textScale, model.settings.textScale)
        .frame(minWidth: 900, minHeight: 560)
        .containerBackground(for: .window) { WindowMaterial() }
        .preferredColorScheme(nil)
    }
}

struct ProblemView: View {
    let message: String
    var body: some View {
        VStack(spacing: DS.Space.l) {
            Glyph(.warning, size: 28, color: .ink2)
            Text("Dayleaf can’t open the journal").type(.title).foregroundStyle(Color.ink)
            Text(message).type(.ui).foregroundStyle(Color.ink2).multilineTextAlignment(.center).frame(maxWidth: 420)
            Button("Show Journal Folder") {
                NSWorkspace.shared.activateFileViewerSelecting([AppModel.defaultLibraryRoot()])
            }
            .buttonStyle(.bordered)
        }
        .padding(DS.Space.xxl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// The open journal: the always-visible sidebar on the window material, and one opaque container holding the
/// top bar, the list for the current place and the page.
struct MainView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        HStack(spacing: 0) {
            SidebarView()
                .frame(width: DS.Size.sidebar)
            ContentContainer {
                VStack(spacing: 0) {
                    MainTopBar()
                    Hairline()
                    GeometryReader { geo in
                        // Narrow containers give the page room with a slimmer list.
                        let listWidth: CGFloat = geo.size.width < 760 ? 272 : DS.Size.list
                        if model.place == .year {
                            YearView()
                        } else {
                            HStack(spacing: 0) {
                                ListColumn()
                                    .frame(width: listWidth)
                                Hairline(vertical: true)
                                EntryPage()
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                            }
                        }
                    }
                }
                .overlay(alignment: .bottom) { NoticeToast() }
                .overlay(alignment: .bottomLeading) { JobBar() }
            }
            .padding([.top, .trailing, .bottom], DS.Size.containerMargin)
        }
        .ignoresSafeArea()
        .sheet(isPresented: $model.showingVersionHistory) { VersionHistorySheet() }
        .sheet(isPresented: $model.showingPrintRange, onDismiss: { PrintRangeMode.asPDF = false }) {
            PrintRangeSheet(asPDF: PrintRangeMode.asPDF)
        }
        .sheet(isPresented: $model.showingRecentlyDeleted) { RecentlyDeletedSheet() }
        .sheet(item: Binding(get: { model.damaged.isEmpty ? nil : DamagedReport(items: model.damaged) },
                             set: { if $0 == nil { model.damaged = [] } })) { report in
            DamagedSheet(report: report)
        }
        .alert("Delete this entry?", isPresented: $model.showingDeleteConfirmation) {
            Button("Delete", role: .destructive) { Task { await model.deleteCurrentEntry() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("It moves to Recently Deleted and stays there for 30 days.")
        }
    }
}

/// The container's top bar: the place and journal on the leading side; New Entry, Today and Lock, and search
/// on the trailing side.
struct MainTopBar: View {
    @Environment(AppModel.self) private var model
    @FocusState private var searchFocused: Bool

    var body: some View {
        @Bindable var model = model
        TopBar {
            VStack(alignment: .leading, spacing: 1) {
                Text(model.place.title)
                    .font(.headline)
                    .foregroundStyle(Color.ink)
                    .accessibilityAddTraits(.isHeader)
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(Color.ink2)
                    .lineLimit(1)
            }
            .layoutPriority(1)
            Spacer(minLength: 8)
            Button {
                model.newEntry()
            } label: {
                Label("New Entry", systemImage: "square.and.pencil")
            }
            .buttonStyle(.glassProminent)
            .buttonBorderShape(.capsule)
            .controlSize(.large)
            .help("New Entry (⌘N)")
            BarGroup {
                Button { model.go(to: .today) } label: { Image(systemName: "sun.max") }
                    .buttonStyle(BarButtonStyle())
                    .help("Today (⌘T)")
                    .accessibilityLabel("Today")
                Button { Task { await model.lock() } } label: { Image(systemName: "lock") }
                    .buttonStyle(BarButtonStyle())
                    .help("Lock Dayleaf (⇧⌘L)")
                    .accessibilityLabel("Lock Dayleaf")
            }
            BarSearchField(text: $model.query.text, prompt: "Search", focus: $searchFocused)
                .onChange(of: model.query.text) {
                    if !model.query.text.isEmpty, model.place != .search { model.go(to: .search) } else { model.refreshSearch() }
                }
                .onSubmit { if model.place != .search { model.go(to: .search) } }
        }
        .onChange(of: model.searchFocusRequest) { searchFocused = true }
    }

    private var subtitle: String {
        let journal = model.journal(model.journalFilter)?.name ?? "All Journals"
        switch model.place {
        case .search:
            return model.query.isEmpty ? journal : (model.searchResults.count == 1 ? "1 entry" : "\(model.searchResults.count) entries")
        case .year:
            return "\(journal) · \(String(model.shownYear))"
        default:
            return journal
        }
    }
}

/// A short message at the bottom of the window that goes away on its own.
struct NoticeToast: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let notice = model.notice {
            HStack(spacing: DS.Space.m) {
                Text(notice).type(.ui).foregroundStyle(Color.ink)
                Button {
                    model.notice = nil
                } label: {
                    Glyph(.close, size: 11, color: .ink2)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Dismiss")
            }
            .padding(.horizontal, DS.Space.l)
            .padding(.vertical, DS.Space.s + 2)
            .glassEffect(.regular, in: .capsule)
            .padding(.bottom, DS.Space.l)
            .task(id: notice) {
                try? await Task.sleep(for: .seconds(5))
                if model.notice == notice { model.notice = nil }
            }
            .accessibilityElement(children: .contain)
            .onChange(of: notice, initial: true) { AccessibilityNotification.Announcement(notice).post() }
        }
    }
}

/// Progress for imports, exports and printing, with Cancel.
struct JobBar: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let job = model.job {
            HStack(spacing: DS.Space.m) {
                Text(job.title).type(.uiStrong).foregroundStyle(Color.ink)
                ProgressView(value: job.fraction)
                    .progressViewStyle(.linear)
                    .frame(width: 140)
                .accessibilityElement()
                .accessibilityLabel("Progress")
                .accessibilityValue("\(Int(job.fraction * 100)) percent")
                Button("Cancel") { job.task?.cancel() }
                    .buttonStyle(.borderless)
            }
            .padding(.horizontal, DS.Space.l)
            .padding(.vertical, DS.Space.s)
            .glassEffect(.regular, in: .capsule)
            .padding(DS.Space.l)
        }
    }
}

struct DamagedReport: Identifiable {
    let id = UUID()
    let items: [DamagedItem]
}

struct DamagedSheet: View {
    let report: DamagedReport
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        SheetCard(title: "Some files couldn’t be read") {
            Text("Dayleaf moved them to the Damaged folder inside its journal folder, unchanged. Everything else is fine.")
                .type(.ui).foregroundStyle(Color.ink2).fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: DS.Space.xs) {
                ForEach(report.items, id: \.self) { item in
                    Text("\(item.reason): \(item.name)").type(.small).foregroundStyle(Color.ink2)
                }
            }
            HStack {
                Button("Show Damaged Folder") {
                    if let url = report.items.compactMap(\.movedTo).first {
                        NSWorkspace.shared.activateFileViewerSelecting([url])
                    }
                }
                .buttonStyle(.bordered)
                Spacer()
                Button("OK") { dismiss() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            }
        }
    }
}
