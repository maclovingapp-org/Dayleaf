import Foundation

public struct ExportResult: Sendable {
    public var folder: URL
    public var entryCount: Int
    public var attachmentCount: Int
    public var problems: [String]
}

/// The JSON export format: one file describing every entry, with attachments beside it.
public struct JSONExport: Codable, Sendable {
    public struct ExportedAttachment: Codable, Sendable {
        public var id: UUID
        public var filename: String
        public var kind: AttachmentKind
        public var path: String
    }

    public struct ExportedEntry: Codable, Sendable {
        public var id: UUID
        public var journal: String
        public var day: DayKey
        public var createdAt: Date
        public var modifiedAt: Date
        public var starred: Bool
        public var tags: [String]
        /// Markdown, with attachments linked by their path in the export.
        public var text: String
        public var attachments: [ExportedAttachment]
    }

    public var format: String
    public var version: Int
    public var exportedAt: Date
    public var journals: [Journal]
    public var entries: [ExportedEntry]
}

public enum ExportNaming {
    /// A safe file name from free text: no slashes or colons, at most `limit` characters.
    public static func safeName(_ text: String, limit: Int = 60) -> String {
        let banned = CharacterSet(charactersIn: "/\\:*?\"<>|\n\r\t").union(.controlCharacters)
        var cleaned = String(text.unicodeScalars.map { banned.contains($0) ? " " : Character($0) })
        cleaned = cleaned.split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ")
        while cleaned.hasPrefix(".") { cleaned.removeFirst() }
        if cleaned.count > limit { cleaned = String(cleaned.prefix(limit)).trimmingCharacters(in: .whitespaces) }
        return cleaned
    }

    static func unique(_ name: String, ext: String, in used: inout Set<String>) -> String {
        var candidate = "\(name).\(ext)"
        var n = 2
        while used.contains(candidate.lowercased()) {
            candidate = "\(name) \(n).\(ext)"
            n += 1
        }
        used.insert(candidate.lowercased())
        return candidate
    }

    static func time(_ date: Date) -> String {
        let parts = Calendar.journal.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }

    static func timeForFile(_ date: Date) -> String {
        time(date).replacingOccurrences(of: ":", with: "")
    }
}

extension Library {
    /// Writes each entry as a Markdown file with front matter, one folder per journal, attachments beside them.
    /// The files are not encrypted.
    public func exportMarkdown(_ entries: [Entry], contents: LibraryContents, to destination: URL,
                               progress: @Sendable (Double) -> Void) throws -> ExportResult {
        let fm = FileManager.default
        let folder = try makeExportFolder(in: destination, name: "Dayleaf Export")
        var problems: [String] = []
        var attachmentCount = 0
        // By folder: two journals can have the same name, or names that differ only in a "/".
        var usedNames: [String: Set<String>] = [:]
        let journals = Dictionary(contents.journals.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let sorted = entries.sorted { ($0.day, $0.createdAt) < ($1.day, $1.createdAt) }
        for (offset, entry) in sorted.enumerated() {
            try Task.checkCancellation()
            let journal = journals[entry.journalID]
            let journalName = ExportNaming.safeName(journal?.name ?? "Journal")
            let journalFolder = folder.appendingPathComponent(journalName, isDirectory: true)
            try fm.createDirectory(at: journalFolder, withIntermediateDirectories: true)
            var used = usedNames[journalName.lowercased()] ?? []
            // Attachments first, so the Markdown can link to the names they got.
            var linkFor: [UUID: String] = [:]
            for info in entry.referencedAttachments {
                do {
                    let data = try loadAttachment(id: info.id)
                    let attachmentsFolder = journalFolder.appendingPathComponent("attachments", isDirectory: true)
                    try fm.createDirectory(at: attachmentsFolder, withIntermediateDirectories: true)
                    let base = ExportNaming.safeName((info.filename as NSString).deletingPathExtension, limit: 40)
                    let ext = (info.filename as NSString).pathExtension
                    var name = "\(info.id.uuidString.prefix(8)) \(base)"
                    if !ext.isEmpty { name += ".\(ext)" }
                    try data.write(to: attachmentsFolder.appendingPathComponent(name), options: .atomic)
                    linkFor[info.id] = "attachments/" + (name.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? name)
                    attachmentCount += 1
                } catch {
                    problems.append("An attachment in the entry of \(entry.day) could not be read")
                }
            }
            var body = AttachmentMarkup.rewrite(entry.body) { ref in
                guard let link = linkFor[ref.id] else { return "" }
                return "![\(AttachmentMarkup.escapeCaption(ref.caption))](\(link))"
            }
            if !body.hasSuffix("\n") { body += "\n" }
            var front = "---\n"
            front += "date: \(entry.day) \(ExportNaming.time(entry.createdAt))\n"
            front += "journal: \(yamlValue(journal?.name ?? "Journal"))\n"
            if !entry.tags.isEmpty { front += "tags: [\(entry.tags.map(yamlValue).joined(separator: ", "))]\n" }
            if entry.starred { front += "starred: true\n" }
            front += "---\n\n"
            let title = ExportNaming.safeName(entry.title)
            let base = "\(entry.day) \(ExportNaming.timeForFile(entry.createdAt))" + (title.isEmpty ? "" : " \(title)")
            let filename = ExportNaming.unique(base, ext: "md", in: &used)
            usedNames[journalName.lowercased()] = used
            try Data((front + body).utf8).write(to: journalFolder.appendingPathComponent(filename), options: .atomic)
            progress(Double(offset + 1) / Double(max(1, sorted.count)))
        }
        return ExportResult(folder: folder, entryCount: sorted.count, attachmentCount: attachmentCount, problems: problems)
    }

    /// Writes one JSON file with every entry, and the attachments in a folder beside it. Not encrypted.
    public func exportJSON(_ entries: [Entry], contents: LibraryContents, to destination: URL,
                           progress: @Sendable (Double) -> Void) throws -> ExportResult {
        let fm = FileManager.default
        let folder = try makeExportFolder(in: destination, name: "Dayleaf Export (JSON)")
        let attachmentsFolder = folder.appendingPathComponent("attachments", isDirectory: true)
        var problems: [String] = []
        var exported: [JSONExport.ExportedEntry] = []
        var attachmentCount = 0
        let journals = Dictionary(contents.journals.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let sorted = entries.sorted { ($0.day, $0.createdAt) < ($1.day, $1.createdAt) }
        for (offset, entry) in sorted.enumerated() {
            try Task.checkCancellation()
            var files: [JSONExport.ExportedAttachment] = []
            var pathFor: [UUID: String] = [:]
            for info in entry.referencedAttachments {
                do {
                    let data = try loadAttachment(id: info.id)
                    try fm.createDirectory(at: attachmentsFolder, withIntermediateDirectories: true)
                    let name = "\(info.id.uuidString)-\(ExportNaming.safeName(info.filename, limit: 80))"
                    try data.write(to: attachmentsFolder.appendingPathComponent(name), options: .atomic)
                    let path = "attachments/\(name)"
                    pathFor[info.id] = path
                    files.append(.init(id: info.id, filename: info.filename, kind: info.kind, path: path))
                    attachmentCount += 1
                } catch {
                    problems.append("An attachment in the entry of \(entry.day) could not be read")
                }
            }
            let text = AttachmentMarkup.rewrite(entry.body) { ref in
                guard let path = pathFor[ref.id] else { return "" }
                return "![\(AttachmentMarkup.escapeCaption(ref.caption))](\(path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? path))"
            }
            exported.append(.init(id: entry.id, journal: journals[entry.journalID]?.name ?? "Journal", day: entry.day,
                                  createdAt: entry.createdAt, modifiedAt: entry.modifiedAt, starred: entry.starred,
                                  tags: entry.tags, text: text, attachments: files))
            progress(Double(offset + 1) / Double(max(1, sorted.count)))
        }
        let document = JSONExport(format: "dayleaf-export", version: 1, exportedAt: Date(), journals: contents.journals,
                                  entries: exported)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(document).write(to: folder.appendingPathComponent("Dayleaf.json"), options: .atomic)
        return ExportResult(folder: folder, entryCount: exported.count, attachmentCount: attachmentCount, problems: problems)
    }

    private nonisolated func makeExportFolder(in destination: URL, name: String) throws -> URL {
        let fm = FileManager.default
        let stamp = DayKey.today.description
        var folder = destination.appendingPathComponent("\(name) \(stamp)", isDirectory: true)
        var n = 2
        while fm.fileExists(atPath: folder.path) {
            folder = destination.appendingPathComponent("\(name) \(stamp) \(n)", isDirectory: true)
            n += 1
        }
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    private nonisolated func yamlValue(_ text: String) -> String {
        let needsQuotes = text.contains { ":#[]{},\"'".contains($0) } || text.hasPrefix(" ") || text.hasSuffix(" ")
        guard needsQuotes else { return text }
        return "\"" + text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }
}
