import CryptoKit
import Foundation

/// The unencrypted description of a library: how to turn the passphrase or recovery key into the master key.
/// It holds no journal content.
public struct LibraryMeta: Codable, Sendable {
    public var format: Int
    public var createdAt: Date
    public var kdf: KeyDerivation
    public var wrappedByPassphrase: Data
    public var recoverySalt: Data
    public var wrappedByRecovery: Data
    public var keyCheck: Data
    public var inboxPublicKey: Data

    public static let currentFormat = 1
}

/// A file Dayleaf could not read. Damaged files are moved aside to the library's "Damaged" folder, never deleted.
public struct DamagedItem: Hashable, Sendable {
    public var name: String
    public var reason: String
    public var movedTo: URL?
}

/// A quick note written from the quick-entry panel, possibly while the journal was locked.
public struct QuickNote: Codable, Sendable, Identifiable {
    public var id: UUID
    public var journalID: UUID?
    public var createdAt: Date
    public var day: DayKey
    public var text: String

    public init(id: UUID = UUID(), journalID: UUID?, createdAt: Date = Date(), day: DayKey, text: String) {
        self.id = id
        self.journalID = journalID
        self.createdAt = createdAt
        self.day = day
        self.text = text
    }
}

/// One saved earlier version of an entry.
public struct HistoryVersion: Hashable, Sendable, Identifiable {
    public var id: String { url.lastPathComponent }
    public var savedAt: Date
    public var url: URL
}

/// A searchable record of one entry, kept in the encrypted index so lists, the calendar and search work
/// without decrypting every entry.
public struct IndexedEntry: Codable, Sendable, Hashable {
    public var summary: EntrySummary
    /// Folded search terms, space separated.
    public var terms: String
    /// The entry file's modification date when it was indexed.
    public var fileStamp: Date
}

public struct IndexFile: Codable, Sendable {
    public var version: Int
    public var entries: [IndexedEntry]

    public init(version: Int, entries: [IndexedEntry]) {
        self.version = version
        self.entries = entries
    }

    public static let currentVersion = 1
}

/// A Dayleaf library: a folder with one encrypted file per entry and per attachment, an encrypted index and an
/// encrypted contents file (journals, templates, prompts). Damage stays local to one file.
public actor Library {
    public nonisolated let root: URL
    private var meta: LibraryMeta
    private var key: SymmetricKey?
    /// Entries that could not be written (a full disk), still encrypted, by id. They are written with the next
    /// save, unlock or quit, and stay here while the journal is locked.
    private var unwritten: [UUID: Data] = [:]

    /// A new history version is kept when the previous save is older than this.
    public var historyInterval: TimeInterval = 5 * 60
    public var historyLimit = 30
    public static let deletedRetention: TimeInterval = 30 * 24 * 3600

    public nonisolated var entriesURL: URL { root.appendingPathComponent("Entries", isDirectory: true) }
    public nonisolated var attachmentsURL: URL { root.appendingPathComponent("Attachments", isDirectory: true) }
    public nonisolated var historyURL: URL { root.appendingPathComponent("History", isDirectory: true) }
    public nonisolated var inboxURL: URL { root.appendingPathComponent("Inbox", isDirectory: true) }
    public nonisolated var deletedURL: URL { root.appendingPathComponent("Recently Deleted", isDirectory: true) }
    public nonisolated var damagedURL: URL { root.appendingPathComponent("Damaged", isDirectory: true) }
    nonisolated var metaURL: URL { root.appendingPathComponent("library.json") }
    nonisolated var contentsURL: URL { root.appendingPathComponent("contents.dlf") }
    nonisolated var indexURL: URL { root.appendingPathComponent("index.dlf") }

    private init(root: URL, meta: LibraryMeta, key: SymmetricKey?) {
        self.root = root
        self.meta = meta
        self.key = key
    }

    // MARK: Creating and opening

    public static func exists(at root: URL) -> Bool {
        FileManager.default.fileExists(atPath: root.appendingPathComponent("library.json").path)
    }

    /// Creates a new library protected by `passphrase`. Returns it unlocked, with the recovery key to show once.
    public static func create(at root: URL, passphrase: String, contents: LibraryContents = .starter(),
                              iterations: Int = KeyDerivation.defaultIterations) throws -> (Library, String) {
        guard passphrase.count >= 8 else { throw VaultError.passphraseTooShort }
        guard !exists(at: root) else { throw VaultError.libraryExists }
        let fm = FileManager.default
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        let master = SymmetricKey(size: .bits256)
        let recovery = RecoveryKey.generate()
        let meta = try makeMeta(master: master, passphrase: passphrase, recovery: recovery, iterations: iterations,
                                createdAt: Date())
        let library = Library(root: root, meta: meta, key: master)
        for dir in [library.entriesURL, library.attachmentsURL, library.historyURL, library.inboxURL] {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        try writeMeta(meta, to: library.metaURL)
        let data = try JSONEncoder().encode(contents)
        try Envelope.seal(data, kind: .contents, identity: "contents", key: master).write(to: library.contentsURL, options: .atomic)
        return (library, recovery)
    }

    /// Opens an existing library, locked.
    public static func open(at root: URL) throws -> Library {
        let url = root.appendingPathComponent("library.json")
        guard let data = try? Data(contentsOf: url) else { throw VaultError.noLibrary }
        let meta: LibraryMeta
        do {
            meta = try JSONDecoder().decode(LibraryMeta.self, from: data)
        } catch {
            // A newer format may add fields we can't read; check the version before calling it damaged.
            if let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let format = object["format"] as? Int, format > LibraryMeta.currentFormat {
                throw VaultError.newerFormat(format)
            }
            throw VaultError.damaged("library.json")
        }
        if meta.format > LibraryMeta.currentFormat { throw VaultError.newerFormat(meta.format) }
        guard meta.kdf.isValid else { throw VaultError.damaged("library.json") }
        let library = Library(root: root, meta: meta, key: nil)
        let fm = FileManager.default
        for dir in [library.entriesURL, library.attachmentsURL, library.historyURL, library.inboxURL] {
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return library
    }

    private static func makeMeta(master: SymmetricKey, passphrase: String, recovery: String, iterations: Int,
                                 createdAt: Date) throws -> LibraryMeta {
        let kdf = KeyDerivation(iterations: iterations)
        let passKey = kdf.deriveKey(from: passphrase)
        let recoverySalt = KeyDerivation.randomBytes(16)
        guard let recoveryKey = RecoveryKey.key(from: recovery, salt: recoverySalt) else { throw VaultError.wrongRecoveryKey }
        let masterData = master.withUnsafeBytes { Data($0) }
        return LibraryMeta(
            format: LibraryMeta.currentFormat,
            createdAt: createdAt,
            kdf: kdf,
            wrappedByPassphrase: try wrap(masterData, with: passKey),
            recoverySalt: recoverySalt,
            wrappedByRecovery: try wrap(masterData, with: recoveryKey),
            keyCheck: try Envelope.seal(Data("dayleaf".utf8), kind: .keyCheck, identity: "key-check", key: master),
            inboxPublicKey: Inbox.privateKey(from: master).publicKey.rawRepresentation
        )
    }

    private static func wrap(_ master: Data, with key: SymmetricKey) throws -> Data {
        guard let combined = try AES.GCM.seal(master, using: key, authenticating: Data("dayleaf master key".utf8)).combined else {
            throw VaultError.damaged("wrap")
        }
        return combined
    }

    private static func unwrap(_ wrapped: Data, with key: SymmetricKey) -> SymmetricKey? {
        guard let box = try? AES.GCM.SealedBox(combined: wrapped),
              let data = try? AES.GCM.open(box, using: key, authenticating: Data("dayleaf master key".utf8)) else { return nil }
        return SymmetricKey(data: data)
    }

    private static func writeMeta(_ meta: LibraryMeta, to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(meta).write(to: url, options: .atomic)
    }

    // MARK: Locking

    public var isUnlocked: Bool { key != nil }

    public func unlock(passphrase: String) throws {
        let derived = meta.kdf.deriveKey(from: passphrase)
        guard let master = Self.unwrap(meta.wrappedByPassphrase, with: derived) else { throw VaultError.wrongPassphrase }
        key = master
    }

    public func unlock(recoveryKey: String) throws {
        guard let derived = RecoveryKey.key(from: recoveryKey, salt: meta.recoverySalt),
              let master = Self.unwrap(meta.wrappedByRecovery, with: derived) else { throw VaultError.wrongRecoveryKey }
        key = master
    }

    /// Unlocks with the raw master key (held in the Keychain behind Touch ID).
    public func unlock(masterKey: Data) throws {
        let candidate = SymmetricKey(data: masterKey)
        guard (try? Envelope.open(meta.keyCheck, kind: .keyCheck, identity: "key-check", key: candidate)) != nil else {
            throw VaultError.wrongPassphrase
        }
        key = candidate
    }

    public func lock() {
        key = nil
    }

    /// The master key, for storing in the Keychain behind Touch ID. Only while unlocked.
    public func masterKeyData() throws -> Data {
        guard let key else { throw VaultError.locked }
        return key.withUnsafeBytes { Data($0) }
    }

    /// Checks a passphrase without changing the lock state.
    public func verify(passphrase: String) -> Bool {
        Self.unwrap(meta.wrappedByPassphrase, with: meta.kdf.deriveKey(from: passphrase)) != nil
    }

    public func changePassphrase(to newPassphrase: String, iterations: Int? = nil) throws {
        guard let key else { throw VaultError.locked }
        guard newPassphrase.count >= 8 else { throw VaultError.passphraseTooShort }
        let kdf = KeyDerivation(iterations: iterations ?? meta.kdf.iterations)
        var updated = meta
        updated.kdf = kdf
        updated.wrappedByPassphrase = try Self.wrap(key.withUnsafeBytes { Data($0) }, with: kdf.deriveKey(from: newPassphrase))
        try Self.writeMeta(updated, to: metaURL)
        meta = updated
    }

    /// Opens with the recovery key and sets a new passphrase. The recovery key keeps working.
    public func resetPassphrase(recoveryKey: String, newPassphrase: String) throws {
        try unlock(recoveryKey: recoveryKey)
        try changePassphrase(to: newPassphrase)
    }

    /// Makes a new recovery key; the old one stops working.
    public func regenerateRecoveryKey() throws -> String {
        guard let key else { throw VaultError.locked }
        let recovery = RecoveryKey.generate()
        let salt = KeyDerivation.randomBytes(16)
        guard let recoveryKey = RecoveryKey.key(from: recovery, salt: salt) else { throw VaultError.wrongRecoveryKey }
        var updated = meta
        updated.recoverySalt = salt
        updated.wrappedByRecovery = try Self.wrap(key.withUnsafeBytes { Data($0) }, with: recoveryKey)
        try Self.writeMeta(updated, to: metaURL)
        meta = updated
        return recovery
    }

    private func requireKey() throws -> SymmetricKey {
        guard let key else { throw VaultError.locked }
        return key
    }

    // MARK: Contents (journals, templates, prompts)

    public func loadContents() throws -> LibraryContents {
        let key = try requireKey()
        let data = try Data(contentsOf: contentsURL)
        let plain = try Envelope.open(data, kind: .contents, identity: "contents", key: key)
        return try JSONDecoder().decode(LibraryContents.self, from: plain)
    }

    public func saveContents(_ contents: LibraryContents) throws {
        let key = try requireKey()
        let data = try JSONEncoder().encode(contents)
        try Envelope.seal(data, kind: .contents, identity: "contents", key: key).write(to: contentsURL, options: .atomic)
    }

    // MARK: Entries

    nonisolated func entryURL(_ id: UUID) -> URL { entriesURL.appendingPathComponent("\(id.uuidString).dlf") }

    public func loadEntry(id: UUID) throws -> Entry {
        let key = try requireKey()
        let url = entryURL(id)
        guard let data = unwritten[id] ?? (try? Data(contentsOf: url)) else { throw VaultError.notFound }
        return try decodeEntry(data, id: id, key: key, url: url)
    }

    private func decodeEntry(_ data: Data, id: UUID, key: SymmetricKey, url: URL) throws -> Entry {
        let plain = try Envelope.open(data, kind: .entry, identity: id.uuidString, key: key)
        do {
            var entry = try JSONDecoder().decode(Entry.self, from: plain)
            entry.day = entry.day.inJournalCalendar(createdAt: entry.createdAt)
            return entry
        } catch {
            throw VaultError.damaged("entry contents")
        }
    }

    /// Saves an entry atomically, keeping the previous save as a history version when it is old enough.
    public func save(_ entry: Entry) throws {
        let key = try requireKey()
        let url = entryURL(entry.id)
        let fm = FileManager.default
        if let attributes = try? fm.attributesOfItem(atPath: url.path),
           let previousSave = attributes[.modificationDate] as? Date {
            let versions = historyVersions(for: entry.id)
            let lastKept = versions.first?.savedAt ?? .distantPast
            if previousSave.timeIntervalSince(lastKept) >= historyInterval {
                keepHistory(of: entry.id, from: url, savedAt: previousSave)
            }
        }
        let data = try JSONEncoder().encode(entry)
        let sealed = try Envelope.seal(data, kind: .entry, identity: entry.id.uuidString, key: key)
        do {
            try sealed.write(to: url, options: .atomic)
        } catch {
            unwritten[entry.id] = sealed
            throw error
        }
        unwritten[entry.id] = nil
        writeUnwritten()
    }

    /// Tries again to write entries that could not be written before. Returns whether none are left.
    @discardableResult
    public func writeUnwritten() -> Bool {
        for (id, data) in unwritten {
            guard (try? data.write(to: entryURL(id), options: .atomic)) != nil else { return false }
            unwritten[id] = nil
        }
        return true
    }

    private func keepHistory(of id: UUID, from url: URL, savedAt: Date) {
        let fm = FileManager.default
        let folder = historyURL.appendingPathComponent(id.uuidString, isDirectory: true)
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = "\(Int64(savedAt.timeIntervalSince1970 * 1000)).dlf"
        try? fm.copyItem(at: url, to: folder.appendingPathComponent(name))
        let versions = historyVersions(for: id)
        if versions.count > historyLimit {
            for old in versions.suffix(from: historyLimit) { try? fm.removeItem(at: old.url) }
        }
    }

    /// Earlier versions of an entry, newest first.
    public func historyVersions(for id: UUID) -> [HistoryVersion] {
        let folder = historyURL.appendingPathComponent(id.uuidString, isDirectory: true)
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return names.compactMap { name -> HistoryVersion? in
            guard name.hasSuffix(".dlf"), let ms = Int64(name.dropLast(4)) else { return nil }
            return HistoryVersion(savedAt: Date(timeIntervalSince1970: Double(ms) / 1000),
                                  url: folder.appendingPathComponent(name))
        }
        .sorted { $0.savedAt > $1.savedAt }
    }

    public func loadHistoryVersion(_ version: HistoryVersion, of id: UUID) throws -> Entry {
        let key = try requireKey()
        let data = try Data(contentsOf: version.url)
        return try decodeEntry(data, id: id, key: key, url: version.url)
    }

    /// Moves an entry to Recently Deleted, where it stays for 30 days.
    public func delete(entryID id: UUID) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: deletedURL, withIntermediateDirectories: true)
        let target = deletedURL.appendingPathComponent("\(id.uuidString).dlf")
        writeUnwritten()
        try? fm.removeItem(at: target)
        try fm.moveItem(at: entryURL(id), to: target)
        // Touch it so the 30 days count from deletion.
        try? fm.setAttributes([.modificationDate: Date()], ofItemAtPath: target.path)
    }

    public func restoreDeleted(id: UUID) throws -> Entry {
        let fm = FileManager.default
        let source = deletedURL.appendingPathComponent("\(id.uuidString).dlf")
        try fm.moveItem(at: source, to: entryURL(id))
        try? fm.setAttributes([.modificationDate: Date()], ofItemAtPath: entryURL(id).path)
        return try loadEntry(id: id)
    }

    /// Entries in Recently Deleted, with when they were deleted.
    public func deletedEntries() throws -> [(entry: Entry, deletedAt: Date)] {
        let key = try requireKey()
        let fm = FileManager.default
        let urls = (try? fm.contentsOfDirectory(at: deletedURL, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        return urls.compactMap { url in
            guard url.pathExtension == "dlf", let id = UUID(uuidString: url.deletingPathExtension().lastPathComponent),
                  let data = try? Data(contentsOf: url),
                  let entry = try? decodeEntry(data, id: id, key: key, url: url) else { return nil }
            let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? Date()
            return (entry, date)
        }
        .sorted { $0.deletedAt > $1.deletedAt }
    }

    /// Permanently removes deleted entries older than 30 days, with their attachments and history.
    public func purgeDeleted(now: Date = Date(), olderThan age: TimeInterval = Library.deletedRetention) throws {
        let key = try requireKey()
        let fm = FileManager.default
        let urls = (try? fm.contentsOfDirectory(at: deletedURL, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        for url in urls where url.pathExtension == "dlf" {
            let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? now
            guard now.timeIntervalSince(date) > age,
                  let id = UUID(uuidString: url.deletingPathExtension().lastPathComponent) else { continue }
            if let data = try? Data(contentsOf: url), let entry = try? decodeEntry(data, id: id, key: key, url: url) {
                for attachment in entry.attachments { try? fm.removeItem(at: attachmentURL(attachment.id)) }
            }
            try? fm.removeItem(at: historyURL.appendingPathComponent(id.uuidString, isDirectory: true))
            try? fm.removeItem(at: url)
        }
    }

    // MARK: Attachments

    nonisolated func attachmentURL(_ id: UUID) -> URL { attachmentsURL.appendingPathComponent("\(id.uuidString).dlf") }

    public func saveAttachment(_ data: Data, id: UUID) throws {
        let key = try requireKey()
        try Envelope.seal(data, kind: .attachment, identity: id.uuidString, key: key)
            .write(to: attachmentURL(id), options: .atomic)
    }

    public func loadAttachment(id: UUID) throws -> Data {
        let key = try requireKey()
        guard let data = try? Data(contentsOf: attachmentURL(id)) else { throw VaultError.notFound }
        return try Envelope.open(data, kind: .attachment, identity: id.uuidString, key: key)
    }

    // MARK: Index

    public func loadIndex() -> IndexFile? {
        guard let key, let data = try? Data(contentsOf: indexURL),
              let plain = try? Envelope.open(data, kind: .index, identity: "index", key: key),
              let file = try? JSONDecoder().decode(IndexFile.self, from: plain),
              file.version == IndexFile.currentVersion else { return nil }
        return IndexFile(version: file.version, entries: file.entries.map { item in
            var item = item
            item.summary.day = item.summary.day.inJournalCalendar(createdAt: item.summary.createdAt)
            return item
        })
    }

    public func saveIndex(_ file: IndexFile) throws {
        let key = try requireKey()
        let data = try JSONEncoder().encode(file)
        try Envelope.seal(data, kind: .index, identity: "index", key: key).write(to: indexURL, options: .atomic)
    }

    /// Brings an index up to date with the entry files: reads new and changed entries, drops removed ones.
    /// Damaged entries are moved aside and reported.
    public func refreshIndex(_ existing: IndexFile?) throws -> (index: IndexFile, changed: Bool, damaged: [DamagedItem]) {
        let key = try requireKey()
        writeUnwritten()
        let fm = FileManager.default
        let urls = (try? fm.contentsOfDirectory(at: entriesURL, includingPropertiesForKeys: [.contentModificationDateKey],
                                                 options: [.skipsHiddenFiles])) ?? []
        var known: [UUID: IndexedEntry] = [:]
        for item in existing?.entries ?? [] { known[item.summary.id] = item }
        var result: [IndexedEntry] = []
        result.reserveCapacity(urls.count)
        var damaged: [DamagedItem] = []
        var changed = false
        var seen = Set<UUID>()
        for url in urls where url.pathExtension == "dlf" {
            guard let id = UUID(uuidString: url.deletingPathExtension().lastPathComponent) else { continue }
            seen.insert(id)
            let stamp = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            if let item = known[id], abs(item.fileStamp.timeIntervalSince(stamp)) < 0.001 {
                result.append(item)
                continue
            }
            changed = true
            do {
                let data = try Data(contentsOf: url)
                let entry = try decodeEntry(data, id: id, key: key, url: url)
                result.append(IndexedEntry(summary: EntrySummary(entry: entry), terms: SearchTerms.terms(for: entry),
                                           fileStamp: stamp))
            } catch let error as VaultError {
                if case .newerFormat = error {
                    damaged.append(DamagedItem(name: url.lastPathComponent, reason: "Made by a newer version of Dayleaf", movedTo: nil))
                } else {
                    damaged.append(setAside(url, reason: "Could not be decrypted"))
                }
            } catch {
                // The file can't be read right now (permissions, a failing disk). Leave it where it is, and
                // don't let it keep the other entries from being listed.
                damaged.append(DamagedItem(name: url.lastPathComponent, reason: "Could not be read", movedTo: nil))
                if let item = known[id] { result.append(item) }
            }
        }
        if let existing, existing.entries.contains(where: { !seen.contains($0.summary.id) }) { changed = true }
        return (IndexFile(version: IndexFile.currentVersion, entries: result), changed, damaged)
    }

    /// Re-reads one entry's file stamp after saving, for the index.
    public func indexed(_ entry: Entry) -> IndexedEntry {
        let url = entryURL(entry.id)
        let stamp = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? Date()
        return IndexedEntry(summary: EntrySummary(entry: entry), terms: SearchTerms.terms(for: entry), fileStamp: stamp)
    }

    /// Moves a damaged file to the Damaged folder so it is never overwritten or silently lost.
    private func setAside(_ url: URL, reason: String) -> DamagedItem {
        let fm = FileManager.default
        try? fm.createDirectory(at: damagedURL, withIntermediateDirectories: true)
        let stamp = Int(Date().timeIntervalSince1970)
        let target = damagedURL.appendingPathComponent("\(stamp)-\(url.lastPathComponent)")
        do {
            try fm.moveItem(at: url, to: target)
            return DamagedItem(name: url.lastPathComponent, reason: reason, movedTo: target)
        } catch {
            return DamagedItem(name: url.lastPathComponent, reason: reason, movedTo: nil)
        }
    }

    /// Every entry, decrypted (for printing).
    public func allEntries() throws -> [Entry] { try readAllEntries().entries }

    /// Every entry, decrypted, and how many entry files could not be read (for export, which must say so).
    public func readAllEntries() throws -> (entries: [Entry], unreadable: Int) {
        let key = try requireKey()
        writeUnwritten()
        let urls = (try? FileManager.default.contentsOfDirectory(at: entriesURL, includingPropertiesForKeys: nil)) ?? []
            .filter { $0.pathExtension == "dlf" && UUID(uuidString: $0.deletingPathExtension().lastPathComponent) != nil }
        let entries = urls.compactMap { url -> Entry? in
            guard let id = UUID(uuidString: url.deletingPathExtension().lastPathComponent),
                  let data = try? Data(contentsOf: url) else { return nil }
            return try? decodeEntry(data, id: id, key: key, url: url)
        }
        return (entries, urls.count - entries.count)
    }

    // MARK: Inbox

    /// Seals a quick note to the library's public key. Works while locked.
    public nonisolated func writeInbox(_ note: QuickNote) throws {
        let publicKey = try Curve25519.KeyAgreement.PublicKey(rawRepresentation: inboxPublicKey)
        let data = try JSONEncoder().encode(note)
        try FileManager.default.createDirectory(at: inboxURL, withIntermediateDirectories: true)
        try Inbox.seal(data, to: publicKey).write(to: inboxURL.appendingPathComponent("\(note.id.uuidString).dlq"),
                                                 options: .atomic)
    }

    private nonisolated var inboxPublicKey: Data {
        // Read from disk so this works from any thread without touching actor state.
        (try? JSONDecoder().decode(LibraryMeta.self, from: Data(contentsOf: metaURL)))?.inboxPublicKey ?? Data()
    }

    /// Opens every waiting quick note. The caller saves them as entries, then calls `removeInbox`.
    public func pendingInbox() throws -> [QuickNote] {
        let key = try requireKey()
        let privateKey = Inbox.privateKey(from: key)
        let urls = (try? FileManager.default.contentsOfDirectory(at: inboxURL, includingPropertiesForKeys: nil)) ?? []
        var notes: [QuickNote] = []
        for url in urls where url.pathExtension == "dlq" {
            guard let data = try? Data(contentsOf: url) else { continue }
            do {
                let plain = try Inbox.open(data, with: privateKey)
                notes.append(try JSONDecoder().decode(QuickNote.self, from: plain))
            } catch {
                _ = setAside(url, reason: "Quick note could not be decrypted")
            }
        }
        return notes.sorted { $0.createdAt < $1.createdAt }
    }

    public func removeInbox(_ id: UUID) {
        try? FileManager.default.removeItem(at: inboxURL.appendingPathComponent("\(id.uuidString).dlq"))
    }

    public nonisolated var damagedCount: Int {
        ((try? FileManager.default.contentsOfDirectory(atPath: damagedURL.path)) ?? []).count
    }
}
