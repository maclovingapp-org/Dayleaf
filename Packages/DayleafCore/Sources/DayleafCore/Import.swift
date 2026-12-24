import Foundation

/// Where an imported attachment's bytes come from.
public enum AttachmentSource: Sendable, Hashable {
    case file(URL)
    case zipItem(String)
}

public struct ImportedAttachment: Sendable {
    public var info: AttachmentInfo
    public var source: AttachmentSource
}

public struct ImportedEntry: Sendable {
    /// The journal the source names (a Day One journal, a front matter field), if any.
    public var journalName: String?
    public var entry: Entry
    public var attachments: [ImportedAttachment]
}

/// What an import will add, read before anything is written.
public struct ImportPlan: Sendable {
    public var sourceName: String
    public var entries: [ImportedEntry]
    public var skipped: [String]
    var zip: ZipReader?

    public var attachmentCount: Int { entries.reduce(0) { $0 + $1.attachments.count } }
    public var journalNames: [String] {
        var seen = Set<String>()
        return entries.compactMap(\.journalName).filter { seen.insert($0.lowercased()).inserted }
    }

    public func data(for source: AttachmentSource) throws -> Data {
        switch source {
        case let .file(url):
            return try Data(contentsOf: url)
        case let .zipItem(path):
            guard let zip, let item = zip.item(named: path) else { throw VaultError.notFound }
            return try zip.contents(of: item)
        }
    }
}

public enum ImportError: Error, Equatable, Sendable {
    case nothingFound
    case unreadable(String)
}

enum FileKinds {
    static let imageExtensions: Set<String> = ["jpg", "jpeg", "png", "heic", "heif", "gif", "tif", "tiff", "webp", "bmp"]

    static func kind(for filename: String) -> AttachmentKind {
        imageExtensions.contains((filename as NSString).pathExtension.lowercased()) ? .image : .file
    }
}

// MARK: Day One

/// Reads a Day One JSON export: the .zip Day One writes, or that archive unzipped into a folder.
public enum DayOneImporter {
    struct Export: Decodable {
        var entries: [DOEntry]
    }

    struct DOEntry: Decodable {
        var uuid: String?
        var creationDate: String?
        var modifiedDate: String?
        var timeZone: String?
        var text: String?
        var starred: Bool?
        var tags: [String]?
        var photos: [DOMedia]?
        var videos: [DOMedia]?
        var audios: [DOMedia]?
        var pdfAttachments: [DOMedia]?
    }

    struct DOMedia: Decodable {
        var identifier: String?
        var md5: String?
        var type: String?
        var width: Int?
        var height: Int?
    }

    public static func plan(from url: URL) throws -> ImportPlan {
        var isDirectory: ObjCBool = false
        FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory)
        if isDirectory.boolValue {
            return try planFromFolder(url)
        }
        let zip = try ZipReader(url: url)
        let jsonItems = zip.items.filter {
            !$0.isDirectory && $0.path.lowercased().hasSuffix(".json") && !$0.path.hasPrefix("__MACOSX")
        }
        guard !jsonItems.isEmpty else { throw ImportError.nothingFound }
        let prefix = commonFolder(of: jsonItems.map(\.path))
        let available = Set(zip.items.map(\.path))
        var plan = ImportPlan(sourceName: url.deletingPathExtension().lastPathComponent, entries: [], skipped: [], zip: zip)
        for item in jsonItems {
            let data = try zip.contents(of: item)
            let journal = ((item.path as NSString).lastPathComponent as NSString).deletingPathExtension
            try read(data, journal: journal, into: &plan) { folder, file in
                let path = prefix + folder + "/" + file
                return available.contains(path) ? .zipItem(path) : nil
            }
        }
        guard !plan.entries.isEmpty else { throw ImportError.nothingFound }
        return plan
    }

    private static func commonFolder(of paths: [String]) -> String {
        guard let first = paths.first, let slash = first.lastIndex(of: "/") else { return "" }
        return String(first[...slash])
    }

    private static func planFromFolder(_ folder: URL) throws -> ImportPlan {
        let fm = FileManager.default
        let files = (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        let jsons = files.filter { $0.pathExtension.lowercased() == "json" }
        guard !jsons.isEmpty else { throw ImportError.nothingFound }
        var plan = ImportPlan(sourceName: folder.lastPathComponent, entries: [], skipped: [], zip: nil)
        for json in jsons {
            let data = try Data(contentsOf: json)
            try read(data, journal: json.deletingPathExtension().lastPathComponent, into: &plan) { sub, file in
                let url = folder.appendingPathComponent(sub).appendingPathComponent(file)
                return fm.fileExists(atPath: url.path) ? .file(url) : nil
            }
        }
        guard !plan.entries.isEmpty else { throw ImportError.nothingFound }
        return plan
    }

    private static func read(_ data: Data, journal: String, into plan: inout ImportPlan,
                             locate: (String, String) -> AttachmentSource?) throws {
        let export: Export
        do {
            export = try JSONDecoder().decode(Export.self, from: data)
        } catch {
            plan.skipped.append("\(journal).json is not a Day One export")
            return
        }
        let iso = ISO8601DateFormatter()
        let isoFractional = ISO8601DateFormatter()
        isoFractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        func date(_ text: String?) -> Date? {
            guard let text else { return nil }
            return iso.date(from: text) ?? isoFractional.date(from: text)
        }
        for item in export.entries {
            guard let created = date(item.creationDate) else {
                plan.skipped.append("An entry in \(journal) has no date")
                continue
            }
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = item.timeZone.flatMap(TimeZone.init(identifier:)) ?? .current
            var text = MarkdownText.unescape(item.text ?? "")
            var attachments: [ImportedAttachment] = []
            let media: [(DOMedia, String, String)] =
                (item.photos ?? []).map { ($0, "photos", "") }
                + (item.videos ?? []).map { ($0, "videos", "video/") }
                + (item.audios ?? []).map { ($0, "audios", "audio/") }
                + (item.pdfAttachments ?? []).map { ($0, "pdfs", "pdfAttachment/") }
            for (medium, folder, linkKind) in media {
                // The names come from the file being imported; a path in one would reach outside its folder.
                guard let md5 = medium.md5, let type = medium.type, let identifier = medium.identifier,
                      !md5.contains("/"), !type.contains("/"), !md5.hasPrefix(".") else { continue }
                let filename = "\(md5).\(type)"
                guard let source = locate(folder, filename) else {
                    plan.skipped.append("A \(folder.dropLast()) from \(journal) is missing from the export")
                    continue
                }
                let kind: AttachmentKind = folder == "photos" ? .image : .file
                let info = AttachmentInfo(filename: filename, kind: kind, byteCount: 0,
                                          pixelWidth: medium.width, pixelHeight: medium.height)
                attachments.append(ImportedAttachment(info: info, source: source))
                let markup = AttachmentMarkup.markup(id: info.id, caption: "")
                let links = ["![](dayone-moment://\(identifier))", "![](dayone-moment:/\(linkKind)\(identifier))",
                             "![](dayone-moment:/\(identifier))"]
                var replaced = false
                for link in links where text.contains(link) {
                    text = text.replacingOccurrences(of: link, with: "\n" + markup + "\n")
                    replaced = true
                }
                if !replaced { text += "\n\n" + markup }
            }
            text = tidyBlankLines(text)
            let entry = Entry(
                id: item.uuid.flatMap(uuid(fromDayOne:)) ?? UUID(),
                journalID: UUID(),
                day: DayKey(date: created, calendar: calendar),
                createdAt: created,
                modifiedAt: date(item.modifiedDate) ?? created,
                body: text,
                tags: Tags.merge(item.tags ?? []),
                starred: item.starred ?? false,
                attachments: attachments.map(\.info)
            )
            plan.entries.append(ImportedEntry(journalName: journal, entry: entry, attachments: attachments))
        }
    }

    /// Day One identifiers are 32 hex digits; keep them as the entry's id so a second import doesn't duplicate.
    static func uuid(fromDayOne text: String) -> UUID? {
        let hex = text.filter(\.isHexDigit)
        guard hex.count == 32 else { return UUID(uuidString: text) }
        let chars = Array(hex)
        let formatted = [0..<8, 8..<12, 12..<16, 16..<20, 20..<32].map { String(chars[$0]) }.joined(separator: "-")
        return UUID(uuidString: formatted)
    }

    static func tidyBlankLines(_ text: String) -> String {
        var lines: [String] = []
        var blank = 0
        text.enumerateLines { line, _ in
            if line.trimmingCharacters(in: .whitespaces).isEmpty {
                blank += 1
                if blank <= 1 { lines.append("") }
            } else {
                blank = 0
                lines.append(line)
            }
        }
        while lines.first == "" { lines.removeFirst() }
        while lines.last == "" { lines.removeLast() }
        return lines.joined(separator: "\n")
    }
}

// MARK: Markdown and text folders

/// Reads a folder of Markdown or plain text files, one entry per file. Front matter (`date`, `tags`,
/// `starred`, `journal`, `title`) is used when present; otherwise the date comes from a yyyy-MM-dd file name or
/// the file's creation date. Images linked on their own line are imported as attachments.
public enum MarkdownFolderImporter {
    static let textExtensions: Set<String> = ["md", "markdown", "mdown", "txt", "text"]

    public static func plan(from folder: URL) throws -> ImportPlan {
        let fm = FileManager.default
        guard let walker = fm.enumerator(at: folder, includingPropertiesForKeys: [.creationDateKey, .isRegularFileKey],
                                         options: [.skipsHiddenFiles, .skipsPackageDescendants]) else {
            throw ImportError.unreadable(folder.lastPathComponent)
        }
        var plan = ImportPlan(sourceName: folder.lastPathComponent, entries: [], skipped: [], zip: nil)
        var files: [URL] = []
        for case let url as URL in walker where textExtensions.contains(url.pathExtension.lowercased()) {
            files.append(url)
        }
        files.sort { $0.path < $1.path }
        for url in files {
            guard let raw = (try? String(contentsOf: url, encoding: .utf8)) ?? (try? String(contentsOf: url, encoding: .isoLatin1)) else {
                plan.skipped.append("\(url.lastPathComponent) could not be read")
                continue
            }
            let created = (try? url.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? Date()
            plan.entries.append(entry(from: raw, fileURL: url, fileCreated: created))
        }
        guard !plan.entries.isEmpty else { throw ImportError.nothingFound }
        return plan
    }

    struct FrontMatter {
        var fields: [String: String] = [:]
        var tags: [String] = []
    }

    static func splitFrontMatter(_ text: String) -> (FrontMatter?, String) {
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n")
        guard normalized.hasPrefix("---\n") else { return (nil, normalized) }
        let rest = normalized.dropFirst(4)
        guard let end = rest.range(of: "\n---\n") ?? (rest.hasSuffix("\n---") ? rest.range(of: "\n---", options: .backwards) : nil) else {
            return (nil, normalized)
        }
        var matter = FrontMatter()
        var listKey: String?
        for line in rest[..<end.lowerBound].split(separator: "\n", omittingEmptySubsequences: false) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("- "), listKey == "tags" {
                matter.tags.append(unquote(String(trimmed.dropFirst(2))))
                continue
            }
            guard let colon = trimmed.firstIndex(of: ":") else { continue }
            let key = trimmed[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            let value = trimmed[trimmed.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            listKey = value.isEmpty ? key : nil
            if key == "tags" || key == "tag" || key == "keywords" {
                let inner = value.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
                matter.tags += inner.split(separator: ",").map { unquote($0.trimmingCharacters(in: .whitespaces)) }
                if value.isEmpty { listKey = "tags" }
            } else {
                matter.fields[key] = unquote(value)
            }
        }
        let body = String(rest[end.upperBound...])
        return (matter, body)
    }

    static func unquote(_ value: String) -> String {
        var v = value
        if v.count >= 2, (v.hasPrefix("\"") && v.hasSuffix("\"")) || (v.hasPrefix("'") && v.hasSuffix("'")) {
            v = String(v.dropFirst().dropLast())
        }
        return v
    }

    static func parseDate(_ text: String) -> (DayKey, Date?)? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        let iso = ISO8601DateFormatter()
        if let date = iso.date(from: trimmed) { return (DayKey(date: date), date) }
        guard trimmed.count >= 10, let day = DayKey(string: trimmed.prefix(10)), (1...9999).contains(day.year) else { return nil }
        let rest = trimmed.dropFirst(10).trimmingCharacters(in: CharacterSet(charactersIn: " T"))
        let parts = rest.split(separator: ":")
        if parts.count >= 2, let h = Int(parts[0]), let m = Int(parts[1].prefix(2)) {
            let date = Calendar.journal.date(from: DateComponents(year: day.year, month: day.month, day: day.day, hour: h, minute: m))
            return (day, date)
        }
        return (day, nil)
    }

    static func entry(from raw: String, fileURL: URL, fileCreated: Date) -> ImportedEntry {
        let (matter, bodyText) = splitFrontMatter(raw)
        var body = bodyText
        var day = DayKey(date: fileCreated)
        var created = fileCreated
        if let dateText = matter?.fields["date"] ?? matter?.fields["created"], let parsed = parseDate(dateText) {
            day = parsed.0
            created = parsed.1 ?? day.date()
        } else if let parsed = parseDate(String(fileURL.deletingPathExtension().lastPathComponent.prefix(10))) {
            day = parsed.0
            created = Calendar.journal.date(bySettingHour: Calendar.journal.component(.hour, from: fileCreated),
                                            minute: Calendar.journal.component(.minute, from: fileCreated), second: 0,
                                            of: day.date()) ?? day.date()
        }
        if let title = matter?.fields["title"], !title.isEmpty, MarkdownText.title(of: body) != title {
            body = "# \(title)\n\n" + body
        }
        // Linked images and files on their own line become attachments.
        var attachments: [ImportedAttachment] = []
        let folder = fileURL.deletingLastPathComponent()
        var lines: [String] = []
        body.enumerateLines { line, _ in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("!["), trimmed.hasSuffix(")"),
               let open = trimmed.range(of: "](", options: .backwards) {
                let caption = String(trimmed[trimmed.index(trimmed.startIndex, offsetBy: 2)..<open.lowerBound])
                var path = String(trimmed[open.upperBound..<trimmed.index(before: trimmed.endIndex)])
                if let space = path.firstIndex(of: " ") { path = String(path[..<space]) } // drop a "title"
                path = path.removingPercentEncoding ?? path
                if !path.contains("://"), !path.hasPrefix(AttachmentMarkup.scheme) {
                    let url = folder.appendingPathComponent(path).standardizedFileURL
                    if FileManager.default.fileExists(atPath: url.path) {
                        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                        let info = AttachmentInfo(filename: url.lastPathComponent, kind: FileKinds.kind(for: url.lastPathComponent),
                                                  byteCount: size)
                        attachments.append(ImportedAttachment(info: info, source: .file(url)))
                        lines.append(AttachmentMarkup.markup(id: info.id, caption: MarkdownText.unescape(caption)))
                        return
                    }
                }
            }
            lines.append(line)
        }
        body = DayOneImporter.tidyBlankLines(lines.joined(separator: "\n"))
        let starred = ["true", "yes", "1"].contains(matter?.fields["starred"]?.lowercased() ?? "")
        let entry = Entry(journalID: UUID(), day: day, createdAt: created, modifiedAt: created, body: body,
                          tags: Tags.merge(matter?.tags ?? []), starred: starred, attachments: attachments.map(\.info))
        return ImportedEntry(journalName: matter?.fields["journal"], entry: entry, attachments: attachments)
    }
}

// MARK: Writing an import

public struct ImportResult: Sendable {
    public var entriesAdded: Int
    public var entriesSkippedAsDuplicates: Int
    public var attachmentsAdded: Int
    public var problems: [String]
    public var contents: LibraryContents
    public var indexed: [IndexedEntry]
}

extension Library {
    /// Writes an import plan into the library. Entries whose id already exists are skipped, so importing the same
    /// export twice adds nothing. Journals named by the source are created when missing; everything else goes to
    /// `fallbackJournal`. Cancellable; `progress` gets 0...1.
    public func importPlan(_ plan: ImportPlan, contents: LibraryContents, fallbackJournal: UUID,
                           progress: @Sendable (Double) -> Void) throws -> ImportResult {
        var contents = contents
        var problems = plan.skipped
        var added = 0
        var duplicates = 0
        var attachmentsAdded = 0
        var indexed: [IndexedEntry] = []
        let palette = JournalColor.allCases
        let total = max(1, plan.entries.count)
        for (offset, item) in plan.entries.enumerated() {
            try Task.checkCancellation()
            if FileManager.default.fileExists(atPath: entryURL(item.entry.id).path) {
                duplicates += 1
                continue
            }
            var entry = item.entry
            if let name = item.journalName?.trimmingCharacters(in: .whitespaces), !name.isEmpty {
                if let existing = contents.journals.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
                    entry.journalID = existing.id
                } else {
                    let journal = Journal(name: name, color: palette[contents.journals.count % palette.count])
                    contents.journals.append(journal)
                    entry.journalID = journal.id
                    // Saved before its first entry, so stopping here never leaves entries in a journal that
                    // doesn't exist.
                    try saveContents(contents)
                }
            } else {
                entry.journalID = fallbackJournal
            }
            var infos: [AttachmentInfo] = []
            for attachment in item.attachments {
                do {
                    let data = try plan.data(for: attachment.source)
                    var info = attachment.info
                    info.byteCount = data.count
                    try saveAttachment(data, id: info.id)
                    infos.append(info)
                    attachmentsAdded += 1
                } catch {
                    problems.append("\(attachment.info.filename) could not be read")
                }
            }
            entry.attachments = infos
            try save(entry)
            indexed.append(self.indexed(entry))
            added += 1
            progress(Double(offset + 1) / Double(total))
        }
        try saveContents(contents)
        return ImportResult(entriesAdded: added, entriesSkippedAsDuplicates: duplicates, attachmentsAdded: attachmentsAdded,
                            problems: problems, contents: contents, indexed: indexed)
    }
}
