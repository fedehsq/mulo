import Foundation
import Security
import Testing

@testable import AmuleEngineCore

@Suite struct LanFrontDecisionsTests {
    /// A software P-256 key on the host: the device's is in the Secure
    /// Enclave, but the certificate's bytes do not depend on where it signs.
    private func makeKey() throws -> SecKey {
        var error: Unmanaged<CFError>?
        let attributes: [String: Any] = [
            kSecAttrKeyType as String: kSecAttrKeyTypeECSECPrimeRandom,
            kSecAttrKeySizeInBits as String: 256,
        ]
        guard let key = SecKeyCreateRandomKey(attributes as CFDictionary, &error) else {
            throw error!.takeRetainedValue() as Error
        }
        return key
    }

    private func certificate(_ key: SecKey) throws -> [UInt8] {
        let point = SecKeyCopyExternalRepresentation(SecKeyCopyPublicKey(key)!, nil)! as Data
        return try lanSelfSignedCertificate(publicPoint: Array(point), serial: Array(repeating: 0xab, count: 8)) {
            var error: Unmanaged<CFError>?
            guard
                let signature = SecKeyCreateSignature(
                    key, .ecdsaSignatureMessageX962SHA256, Data($0) as CFData, &error)
            else { throw error!.takeRetainedValue() as Error }
            return Array(signature as Data)
        }
    }

    // What Security reads back is what protocol §2 says, and the signature
    // is the key's: a DER off by one byte is refused by
    // `SecCertificateCreateWithData`, or read with another name.
    @Test func theCertificateIsSelfSignedByTheKey() throws {
        let key = try makeKey()
        let der = try certificate(key)
        let parsed = try #require(SecCertificateCreateWithData(nil, Data(der) as CFData))
        #expect(SecCertificateCopySubjectSummary(parsed) as String? == "amule-lan")
        let publicKey = try #require(SecCertificateCopyKey(parsed))
        #expect(
            SecKeyCopyExternalRepresentation(publicKey, nil) as Data?
                == SecKeyCopyExternalRepresentation(SecKeyCopyPublicKey(key)!, nil) as Data?)

        let toBeSigned = try #require(lanCertificateToBeSigned(der))
        // After the to-be-signed part, the 12 bytes of the algorithm, then the
        // signature: a BIT STRING (short length) with no unused bits.
        let header = der[1] & 0x80 == 0 ? 2 : 2 + Int(der[1] & 0x7f)
        let bitString = Array(der[(header + toBeSigned.count + 12)...])
        #expect(bitString[0] == 0x03 && bitString[2] == 0x00)
        let signature = Array(bitString[3...])
        var error: Unmanaged<CFError>?
        #expect(
            SecKeyVerifySignature(
                publicKey, .ecdsaSignatureMessageX962SHA256, Data(toBeSigned) as CFData,
                Data(signature) as CFData, &error))
    }

    @Test func theCertificateIsValidFrom2000To2100() throws {
        let der = try certificate(try makeKey())
        let text = String(decoding: der, as: UTF8.self)
        #expect(text.contains("000101000000Z"))
        #expect(text.contains("21000101000000Z"))
    }

    // The fingerprint the client pins: SHA-256 of the DER, as the shared
    // fixture's worked example computes it (protocol §6.6).
    @Test func theFingerprintIsTheSha256OfTheDer() {
        #expect(
            lanCertificateFingerprint(Array(1...32))
                == "ae216c2ef5247a3782c135efa279a3e4cdc61094270f5d2be58c6204b7a612c9")
    }

    @Test func theWifiAddressIsTheLowestIpv4OfTheWifi() {
        func entry(_ name: String, _ address: String, _ mask: String = "255.255.255.0", up: Bool = true)
            -> InterfaceAddress
        {
            InterfaceAddress(interface: name, up: up, loopback: name == "lo0", address: address, netmask: mask)
        }
        let found = wifiIpv4Of([
            entry("lo0", "127.0.0.1", "255.0.0.0"),
            entry("pdp_ip0", "10.1.2.3"),
            entry("en0", "192.168.1.37"),
            entry("en0", "192.168.1.5", "255.255.0.0"),
            entry("en0", "169.254.3.4", "255.255.0.0"),
        ])
        #expect(found?.address == "192.168.1.5")
        #expect(found?.prefixLength == 16)
        #expect(wifiIpv4Of([entry("en0", "192.168.1.37", up: false)]) == nil)
        #expect(wifiIpv4Of([entry("en0", "192.168.1.37", "255.0.255.0")]) == nil)
        #expect(wifiIpv4Of([entry("pdp_ip0", "10.1.2.3")]) == nil)
    }

    @Test func theAppServesInTheForegroundOrHeldByTheAudio() {
        #expect(lanFrontHeld(inBackground: false, keepAlivePlaying: false))
        #expect(lanFrontHeld(inBackground: true, keepAlivePlaying: true))
        #expect(!lanFrontHeld(inBackground: true, keepAlivePlaying: false))
    }

    // The contract with the Dart server, byte for byte.
    @Test func theRelayLineCarriesTheSecretAndThePeer() {
        #expect(
            lanRelayPreamble(secret: "00ff", peer: "192.168.1.20")
                == Array("AMULE-LAN-RELAY 00ff 192.168.1.20\r\n".utf8))
    }

    // The review found the identity wiped on any keychain error: a device
    // locked before its first unlock would have unpaired every client.
    @Test func onlyAMissingIdentityIsMadeAgain() {
        #expect(keychainItemNotFound == errSecItemNotFound)
        #expect(lanIdentityAction(lookupStatus: errSecSuccess) == .use)
        #expect(lanIdentityAction(lookupStatus: errSecItemNotFound) == .create)
        for status in [errSecInteractionNotAllowed, errSecNotAvailable, errSecAuthFailed, errSecDecode] {
            #expect(lanIdentityAction(lookupStatus: status) == .unavailable)
        }
    }

    @Test func handshakesAreLimitedInAllAndPerAddress() {
        #expect(lanAdmitsHandshake(total: 0, fromPeer: 0))
        #expect(lanAdmitsHandshake(total: 7, fromPeer: 1))
        #expect(!lanAdmitsHandshake(total: 3, fromPeer: 2))
        #expect(!lanAdmitsHandshake(total: 8, fromPeer: 0))
    }
}
