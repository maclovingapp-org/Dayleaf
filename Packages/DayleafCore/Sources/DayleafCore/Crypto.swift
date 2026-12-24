import CommonCrypto
import CryptoKit
import Foundation

public enum VaultError: Error, Equatable, Sendable {
    case locked
    case wrongPassphrase
    case wrongRecoveryKey
    /// The file is from a newer version of Dayleaf. It is left untouched.
    case newerFormat(Int)
    /// The file is unreadable (truncated, altered or not a Dayleaf file).
    case damaged(String)
    case notFound
    case passphraseTooShort
    case libraryExists
    case noLibrary
}

/// How a passphrase becomes a key: PBKDF2-HMAC-SHA256, deliberately slow.
public struct KeyDerivation: Codable, Sendable, Equatable {
    public var algorithm: String
    public var iterations: Int
    public var salt: Data

    public static let defaultIterations = 600_000

    /// Whether the values read from library.json can be used.
    var isValid: Bool { (1...100_000_000).contains(iterations) && !salt.isEmpty }

    public init(iterations: Int = KeyDerivation.defaultIterations, salt: Data = KeyDerivation.randomBytes(16)) {
        algorithm = "pbkdf2-sha256"
        self.iterations = iterations
        self.salt = salt
    }

    public func deriveKey(from passphrase: String) -> SymmetricKey {
        let password = Array(passphrase.precomposedStringWithCanonicalMapping.utf8)
        var derived = [UInt8](repeating: 0, count: 32)
        let status = salt.withUnsafeBytes { saltBytes in
            password.withUnsafeBufferPointer { passwordBytes in
                CCKeyDerivationPBKDF(
                    CCPBKDFAlgorithm(kCCPBKDF2),
                    passwordBytes.baseAddress.map { UnsafeRawPointer($0).assumingMemoryBound(to: CChar.self) },
                    passwordBytes.count,
                    saltBytes.bindMemory(to: UInt8.self).baseAddress,
                    salt.count,
                    CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                    UInt32(iterations),
                    &derived,
                    derived.count
                )
            }
        }
        precondition(status == kCCSuccess, "PBKDF2 failed")
        defer { derived.withUnsafeMutableBytes { _ = memset_s($0.baseAddress, $0.count, 0, $0.count) } }
        return SymmetricKey(data: derived)
    }

    public static func randomBytes(_ count: Int) -> Data {
        var bytes = [UInt8](repeating: 0, count: count)
        let status = SecRandomCopyBytes(kSecRandomDefault, count, &bytes)
        precondition(status == errSecSuccess, "No random bytes")
        return Data(bytes)
    }
}

/// The recovery key: 160 random bits written as 32 characters in eight groups of four
/// (Crockford base32: no I, L, O or U, so it reads aloud and types cleanly).
public enum RecoveryKey {
    static let alphabet = Array("0123456789ABCDEFGHJKMNPQRSTVWXYZ")

    public static func generate() -> String {
        format(KeyDerivation.randomBytes(20))
    }

    public static func format(_ bytes: Data) -> String {
        var bits = 0
        var value = 0
        var chars: [Character] = []
        for byte in bytes {
            value = (value << 8) | Int(byte)
            bits += 8
            while bits >= 5 {
                chars.append(alphabet[(value >> (bits - 5)) & 31])
                bits -= 5
            }
            value &= (1 << bits) - 1
        }
        if bits > 0 { chars.append(alphabet[(value << (5 - bits)) & 31]) }
        return stride(from: 0, to: chars.count, by: 4)
            .map { String(chars[$0..<min($0 + 4, chars.count)]) }
            .joined(separator: "-")
    }

    /// Reads a typed or pasted recovery key: case, spaces, dashes and look-alike letters don't matter.
    public static func normalize(_ text: String) -> String? {
        var cleaned = ""
        for ch in text.uppercased() {
            switch ch {
            case "-", " ", "\n", "\t": continue
            case "O": cleaned.append("0")
            case "I", "L": cleaned.append("1")
            default:
                guard alphabet.contains(ch) else { return nil }
                cleaned.append(ch)
            }
        }
        return cleaned.count == 32 ? cleaned : nil
    }

    static func key(from text: String, salt: Data) -> SymmetricKey? {
        guard let normalized = normalize(text) else { return nil }
        // 160 random bits need no slow function; HKDF binds the key to this library.
        return HKDF<SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: Data(normalized.utf8)), salt: salt,
                                      info: Data("dayleaf recovery key".utf8), outputByteCount: 32)
    }
}

/// The on-disk envelope of every encrypted Dayleaf file:
/// magic "DLEF", format version (1 byte), kind (1 byte), then an AES-256-GCM sealed box (nonce, ciphertext, tag).
/// The header and the file's identity are authenticated, so a file can't be swapped for another.
public enum Envelope {
    public static let magic: [UInt8] = Array("DLEF".utf8)
    public static let formatVersion: UInt8 = 1

    public enum Kind: UInt8, Sendable {
        case entry = 1
        case attachment = 2
        case index = 3
        case contents = 4
        case history = 5
        case keyCheck = 6
    }

    public static func seal(_ plaintext: Data, kind: Kind, identity: String, key: SymmetricKey) throws -> Data {
        let header = Data(magic + [formatVersion, kind.rawValue])
        let box = try AES.GCM.seal(plaintext, using: key, authenticating: header + Data(identity.utf8))
        guard let combined = box.combined else { throw VaultError.damaged("seal") }
        return header + combined
    }

    public static func open(_ data: Data, kind: Kind, identity: String, key: SymmetricKey) throws -> Data {
        guard data.count >= 6 + 12 + 16 else { throw VaultError.damaged("too short") }
        let bytes = [UInt8](data.prefix(6))
        guard Array(bytes[0..<4]) == magic else { throw VaultError.damaged("not a Dayleaf file") }
        let version = bytes[4]
        if version > formatVersion { throw VaultError.newerFormat(Int(version)) }
        guard bytes[5] == kind.rawValue else { throw VaultError.damaged("unexpected kind") }
        let header = Data(bytes)
        do {
            let box = try AES.GCM.SealedBox(combined: data.dropFirst(6))
            return try AES.GCM.open(box, using: key, authenticating: header + Data(identity.utf8))
        } catch {
            throw VaultError.damaged("authentication failed")
        }
    }
}

/// Quick entries written while the journal is locked are sealed to the library's public key with HPKE, so they can
/// be saved without the passphrase and read only after unlocking.
public enum Inbox {
    static let suite = HPKE.Ciphersuite.Curve25519_SHA256_ChachaPoly
    static let info = Data("dayleaf inbox v1".utf8)
    static let magic: [UInt8] = Array("DLQB".utf8)

    public static func privateKey(from master: SymmetricKey) -> Curve25519.KeyAgreement.PrivateKey {
        let seed = HKDF<SHA256>.deriveKey(inputKeyMaterial: master, info: Data("dayleaf inbox key".utf8), outputByteCount: 32)
        let raw = seed.withUnsafeBytes { Data($0) }
        // Any 32 bytes are a valid X25519 private key.
        return try! Curve25519.KeyAgreement.PrivateKey(rawRepresentation: raw)
    }

    public static func seal(_ plaintext: Data, to publicKey: Curve25519.KeyAgreement.PublicKey) throws -> Data {
        var sender = try HPKE.Sender(recipientKey: publicKey, ciphersuite: suite, info: info)
        let ciphertext = try sender.seal(plaintext, authenticating: Data(magic))
        let encapsulated = sender.encapsulatedKey
        var out = Data(magic + [1])
        var length = UInt16(encapsulated.count).bigEndian
        out.append(Data(bytes: &length, count: 2))
        out.append(encapsulated)
        out.append(ciphertext)
        return out
    }

    public static func open(_ data: Data, with privateKey: Curve25519.KeyAgreement.PrivateKey) throws -> Data {
        let bytes = [UInt8](data)
        guard bytes.count > 7, Array(bytes[0..<4]) == magic else { throw VaultError.damaged("not an inbox item") }
        if bytes[4] > 1 { throw VaultError.newerFormat(Int(bytes[4])) }
        let length = Int(bytes[5]) << 8 | Int(bytes[6])
        guard bytes.count > 7 + length else { throw VaultError.damaged("short inbox item") }
        let encapsulated = Data(bytes[7..<(7 + length)])
        let ciphertext = Data(bytes[(7 + length)...])
        do {
            var recipient = try HPKE.Recipient(privateKey: privateKey, ciphersuite: suite, info: info,
                                               encapsulatedKey: encapsulated)
            return try recipient.open(ciphertext, authenticating: Data(magic))
        } catch {
            throw VaultError.damaged("inbox item authentication failed")
        }
    }
}
