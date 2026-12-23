import Foundation
import LocalAuthentication
import Security

/// Keeps the journal's master key in the Keychain behind Touch ID.
///
/// The item lives in the data protection Keychain with a `.biometryCurrentSet` access control: macOS itself
/// refuses to release it without a Touch ID match, and adding or removing a fingerprint invalidates it (the
/// person then turns Touch ID on again with the passphrase). If the build has no Keychain entitlement
/// (an unsigned development build), it falls back to an app-only Keychain item gated by a Touch ID check.
enum BiometricUnlock {
    enum Failure: Error { case unavailable, cancelled, notStored, keychain(OSStatus) }

    private static let service = "com.macloving.dayleaf.unlock"
    private static let account = "master-key"

    static var isAvailable: Bool {
        var error: NSError?
        return LAContext().canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error)
    }

    /// Why Touch ID can't be used, in plain words, or nil when it can.
    static var unavailableReason: String? {
        var error: NSError?
        guard !LAContext().canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error) else { return nil }
        switch LAError.Code(rawValue: error?.code ?? 0) {
        case .biometryNotEnrolled: return "Add a fingerprint in System Settings › Touch ID & Password to use it here."
        case .biometryLockout: return "Touch ID is locked. Unlock your Mac with its password first."
        default: return "This Mac has no Touch ID sensor available."
        }
    }

    static func store(_ key: Data) throws {
        remove()
        var error: Unmanaged<CFError>?
        guard let access = SecAccessControlCreateWithFlags(nil, kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
                                                           .biometryCurrentSet, &error) else {
            throw Failure.unavailable
        }
        let protected: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecValueData as String: key,
            kSecAttrAccessControl as String: access,
            kSecUseDataProtectionKeychain as String: true,
        ]
        var status = SecItemAdd(protected as CFDictionary, nil)
        if status == errSecMissingEntitlement {
            let fallback: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: service,
                kSecAttrAccount as String: account,
                kSecValueData as String: key,
                kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
            ]
            status = SecItemAdd(fallback as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw Failure.keychain(status) }
    }

    /// Asks for Touch ID, then reads the key with that authentication (one prompt).
    static func load(reason: String) async throws -> Data {
        let context = LAContext()
        context.localizedFallbackTitle = ""
        do {
            try await context.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, localizedReason: reason)
        } catch let error as LAError where [.userCancel, .appCancel, .systemCancel, .userFallback].contains(error.code) {
            throw Failure.cancelled
        } catch {
            throw Failure.unavailable
        }
        return try await Task.detached {
            for useDataProtection in [true, false] {
                var query: [String: Any] = [
                    kSecClass as String: kSecClassGenericPassword,
                    kSecAttrService as String: service,
                    kSecAttrAccount as String: account,
                    kSecReturnData as String: true,
                    kSecMatchLimit as String: kSecMatchLimitOne,
                    kSecUseAuthenticationContext as String: context,
                ]
                if useDataProtection { query[kSecUseDataProtectionKeychain as String] = true }
                var result: CFTypeRef?
                let status = SecItemCopyMatching(query as CFDictionary, &result)
                if status == errSecSuccess, let data = result as? Data { return data }
                if status != errSecItemNotFound && status != errSecMissingEntitlement { throw Failure.keychain(status) }
            }
            throw Failure.notStored
        }.value
    }

    static func remove() {
        for useDataProtection in [true, false] {
            var query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: service,
                kSecAttrAccount as String: account,
            ]
            if useDataProtection { query[kSecUseDataProtectionKeychain as String] = true }
            SecItemDelete(query as CFDictionary)
        }
    }
}
