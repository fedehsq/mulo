import AmuleEngineCore
import Foundation
import Security

/// The per-install secrets, in the keychain: Android's `AmuleSecretStore.kt`
/// keeps them in a file outside backups, the desktop in its keychain through
/// `flutter_secure_storage`. Here the Swift side writes them, because it is
/// the side that starts the engine and must know them before amuleapi runs.
///
/// `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`: readable while the
/// phone is locked (the engine may start in the background), and never
/// migrated to another device by a backup or a transfer — the twin of
/// Android's `allowBackup="false"` (docs/plans/ios.md, section 5).
enum AmuleSecretStore {
    private static let service = "amule_engine"
    private static let account = "secrets"

    /// The stored secrets, or new ones saved before they are returned. A
    /// keychain that refuses to save still gets the secrets just generated:
    /// the engine runs, and the next start generates and applies others.
    static func loadOrCreate() -> AmuleSecrets {
        if let stored = read().flatMap(parseSecrets) { return stored }
        let created = newSecrets { count in
            var bytes = [UInt8](repeating: 0, count: count)
            precondition(SecRandomCopyBytes(kSecRandomDefault, count, &bytes) == errSecSuccess)
            return bytes
        }
        save(created)
        return created
    }

    static func save(_ secrets: AmuleSecrets) {
        let data = Data(serializeSecrets(secrets).utf8)
        let query = baseQuery()
        let update = SecItemUpdate(query as CFDictionary, [kSecValueData: data] as CFDictionary)
        if update == errSecItemNotFound {
            var item = query
            item[kSecValueData] = data
            item[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            let status = SecItemAdd(item as CFDictionary, nil)
            if status != errSecSuccess { engineLog.error("Keychain: saving the secrets failed (\(status))") }
        } else if update != errSecSuccess {
            engineLog.error("Keychain: updating the secrets failed (\(update))")
        }
    }

    private static func read() -> String? {
        var query = baseQuery()
        query[kSecReturnData] = true
        query[kSecMatchLimit] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else {
            if status != errSecItemNotFound { engineLog.error("Keychain: reading the secrets failed (\(status))") }
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    private static func baseQuery() -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: account]
    }
}
