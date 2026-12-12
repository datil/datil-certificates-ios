#if os(iOS)
import Foundation
import Security
import datil

/// The order identifier is the Datil-generated UUID returned by the sale handoff.
struct CertificateKey {
    enum KeyError: Error { case crypto, keychain(OSStatus) }
    let order: UUID
    private static let initialized = datil_init(nil) == 0

    private var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "com.datil.certificates.issuance.v1",
         kSecAttrAccount as String: order.uuidString.lowercased()]
    }

    private func privateKey() throws -> Data {
        guard Self.initialized else { throw KeyError.crypto }
        var read = query
        read[kSecReturnData as String] = true
        var item: CFTypeRef?
        let status = SecItemCopyMatching(read as CFDictionary, &item)
        if status == errSecSuccess, let data = item as? Data { return data }
        guard status == errSecItemNotFound else { throw KeyError.keychain(status) }

        let generated = try Self.bytes(datil_generate_ec_keypair())
        var record = query
        record[kSecValueData as String] = generated
        record[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        let added = SecItemAdd(record as CFDictionary, nil)
        if added == errSecDuplicateItem {
            let readStatus = SecItemCopyMatching(read as CFDictionary, &item)
            guard readStatus == errSecSuccess, let data = item as? Data else {
                throw KeyError.keychain(readStatus)
            }
            return data
        }
        guard added == errSecSuccess else { throw KeyError.keychain(added) }
        return generated
    }

    func certificateRequest(subject: [String: String]) throws -> Data {
        let json = try JSONEncoder().encode(subject)
        guard let encoded = String(data: json, encoding: .utf8) else { throw KeyError.crypto }
        let key = try privateKey()
        return try key.withUnsafeBytes { bytes in
            try Self.bytes(datil_generate_csr(bytes.bindMemory(to: UInt8.self).baseAddress,
                                              bytes.count, encoded))
        }
    }

    func issuedArchive(certificate: Data, password: String, name: String, profile: String, chain: String) throws -> Data {
        try Self.archive(key: privateKey(), certificate: certificate, password: password, name: name, profile: profile, chain: chain)
    }

    static func archive(key: Data, certificate: Data, password: String, name: String, profile: String, chain: String) throws -> Data {
        guard password.count >= 8, !password.utf8.contains(0), !chain.isEmpty,
              !key.isEmpty, !certificate.isEmpty else { throw KeyError.crypto }
        return try key.withUnsafeBytes { raw in
            try certificate.withUnsafeBytes { leaf in
                try bytes(datil_create_p12_with_chain(raw.bindMemory(to: UInt8.self).baseAddress,
                    raw.count, leaf.bindMemory(to: UInt8.self).baseAddress, leaf.count,
                    password, name, profile, chain))
            }
        }
    }

    func sandboxArchive(password: String) throws -> Data {
        guard password.count >= 8, !password.utf8.contains(0) else { throw KeyError.crypto }
        let key = try privateKey()
        return try key.withUnsafeBytes { storage in
            let bytes = storage.bindMemory(to: UInt8.self)
            let certificate = try Self.bytes(datil_generate_self_signed_cert(
                bytes.baseAddress, bytes.count, #"{"cn":"DATIL SANDBOX - SOLO PRUEBAS","c":"EC"}"#, 1))
            return try certificate.withUnsafeBytes { der in
                try Self.bytes(datil_create_p12(bytes.baseAddress, bytes.count,
                    der.bindMemory(to: UInt8.self).baseAddress, der.count, password, "Datil Sandbox"))
            }
        }
    }

    private static func bytes(_ result: OpaquePointer?) throws -> Data {
        guard let result else { throw KeyError.crypto }
        defer { datil_free_pki_result(result) }
        guard datil_pki_result_success(result) != 0, let start = datil_pki_result_data(result),
              datil_pki_result_data_len(result) > 0 else { throw KeyError.crypto }
        return Data(bytes: start, count: datil_pki_result_data_len(result))
    }
}
#endif
