import AmuleEngineCore
import Foundation
import Security

/// The phone's TLS identity for home sharing (protocol §2): a P-256 key that
/// never leaves the phone, and the self-signed certificate written for it
/// (`lanSelfSignedCertificate`), paired by the keychain into a `SecIdentity`.
/// The client recognises it by fingerprint, never by name.
///
/// On the device the key is made in the **Secure Enclave**: phase 0 measured
/// that a keychain key created with `kSecAttrIsExtractable: false` was
/// exported all the same by `SecKeyCopyExternalRepresentation`, while the
/// Secure Enclave's is not (docs/vendor/ios.md, *The TLS identity*), and that
/// it backs a TLS 1.3 server identity in Network.framework.
struct AmuleLanIdentity {
    let identity: SecIdentity
    let fingerprint: String

    // No app identity: the tag and the label name the plugin's feature.
    private static let tag = Data("amule.engine.lan.tls".utf8)
    private static let label = "amule-engine-lan"

    /// Off the main thread: the first time it makes the key.
    ///
    /// Only an identity the keychain says is not there — nothing yet, or a
    /// key without its certificate — is thrown away and made again: a new
    /// identity, which the Dart server notices by its fingerprint (the
    /// clients pinned the old one, and must scan a new QR). Any other error
    /// leaves sharing unavailable this time and the key where it is
    /// (`lanIdentityAction`): a keychain still locked would otherwise unpair
    /// every device.
    static func loadOrCreate() -> AmuleLanIdentity? {
        let (status, existing) = load()
        switch lanIdentityAction(lookupStatus: status) {
        case .use:
            guard let existing else {
                engineLog.error("Home sharing: the TLS identity is unreadable")
                return nil
            }
            // A certificate stored before it said so (the first builds) is
            // brought to the key's accessibility; a failure changes nothing.
            SecItemUpdate(
                [kSecClass as String: kSecClassCertificate, kSecAttrLabel as String: label] as CFDictionary,
                [kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly] as CFDictionary)
            return existing
        case .unavailable:
            engineLog.error("Home sharing: the keychain did not answer (\(status))")
            return nil
        case .create:
            break
        }
        deleteAll()
        guard let key = createKey(), let certificate = writeCertificate(for: key) else {
            engineLog.error("Home sharing: the TLS identity could not be made")
            return nil
        }
        let added = SecItemAdd(
            [
                kSecClass as String: kSecClassCertificate,
                kSecValueRef as String: certificate,
                kSecAttrLabel as String: label,
                // As the key: never in a backup, never on another device.
                kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
            ] as CFDictionary, nil)
        guard added == errSecSuccess, let made = load().identity else {
            engineLog.error("Home sharing: the certificate was not stored (\(added))")
            deleteAll()
            return nil
        }
        engineLog.info("Home sharing: a new TLS identity")
        return made
    }

    /// The lookup's status, and the identity when it found one that reads.
    private static func load() -> (status: OSStatus, identity: AmuleLanIdentity?) {
        var found: CFTypeRef?
        let status = SecItemCopyMatching(
            [
                kSecClass as String: kSecClassIdentity,
                kSecAttrLabel as String: label,
                kSecReturnRef as String: true,
            ] as CFDictionary, &found)
        guard status == errSecSuccess, let found, CFGetTypeID(found) == SecIdentityGetTypeID() else {
            return (status, nil)
        }
        let identity = found as! SecIdentity
        var certificate: SecCertificate?
        guard SecIdentityCopyCertificate(identity, &certificate) == errSecSuccess, let certificate else {
            return (status, nil)
        }
        let der = SecCertificateCopyData(certificate) as Data
        return (status, AmuleLanIdentity(identity: identity, fingerprint: lanCertificateFingerprint(Array(der))))
    }

    private static func deleteAll() {
        SecItemDelete([kSecClass as String: kSecClassKey, kSecAttrApplicationTag as String: tag] as CFDictionary)
        SecItemDelete([kSecClass as String: kSecClassCertificate, kSecAttrLabel as String: label] as CFDictionary)
    }

    private static func createKey() -> SecKey? {
        var privateAttributes: [String: Any] = [
            kSecAttrIsPermanent as String: true,
            kSecAttrApplicationTag as String: tag,
        ]
        var attributes: [String: Any] = [
            kSecAttrKeyType as String: kSecAttrKeyTypeECSECPrimeRandom,
            kSecAttrKeySizeInBits as String: 256,
        ]
        #if targetEnvironment(simulator)
            // The Simulator has no Secure Enclave. A keychain key there, for
            // development only: on the device it would be exportable (above).
            privateAttributes[kSecAttrIsExtractable as String] = false
            privateAttributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        #else
            attributes[kSecAttrTokenID as String] = kSecAttrTokenIDSecureEnclave
            guard
                let access = SecAccessControlCreateWithFlags(
                    nil, kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly, .privateKeyUsage, nil)
            else { return nil }
            privateAttributes[kSecAttrAccessControl as String] = access
        #endif
        attributes[kSecPrivateKeyAttrs as String] = privateAttributes
        var error: Unmanaged<CFError>?
        guard let key = SecKeyCreateRandomKey(attributes as CFDictionary, &error) else {
            engineLog.error(
                "Home sharing: key not made: \(error?.takeRetainedValue().localizedDescription ?? "", privacy: .public)")
            return nil
        }
        return key
    }

    private static func writeCertificate(for key: SecKey) -> SecCertificate? {
        guard let publicKey = SecKeyCopyPublicKey(key),
            let point = SecKeyCopyExternalRepresentation(publicKey, nil) as Data?
        else { return nil }
        var serial = [UInt8](repeating: 0, count: 8)
        guard SecRandomCopyBytes(kSecRandomDefault, serial.count, &serial) == errSecSuccess else { return nil }
        let der = try? lanSelfSignedCertificate(publicPoint: Array(point), serial: serial) { toBeSigned in
            var error: Unmanaged<CFError>?
            guard
                let signature = SecKeyCreateSignature(
                    key, .ecdsaSignatureMessageX962SHA256, Data(toBeSigned) as CFData, &error)
            else { throw error!.takeRetainedValue() as Error }
            return Array(signature as Data)
        }
        guard let der else { return nil }
        return SecCertificateCreateWithData(nil, Data(der) as CFData)
    }
}
