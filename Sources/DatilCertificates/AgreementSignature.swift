#if os(iOS)
import Foundation
import datil

/// The holder's signature on an agreement, made exactly as the browser
/// ceremony makes it (`trust_web/assets/js/issuance_ops.mjs` and
/// `wasm_sign_pdf_memory`): the FirmaEC CMS profile, one visible mark at the
/// bottom left of page 1, the certificate's common name in the stamp and
/// "Ecuador" as the location. Datil's countersignature draws at the bottom right.
enum AgreementSignature {
    /// 0.71 cm from the left and bottom edges, in PDF points.
    static let markOffset = 0.71 * 28.3465

    static func config(reason: String, commonName: String) throws -> String {
        let profile: [String: Any] = [
            "name": "FirmaEC (Ecuador)",
            "subFilter": "adbe.pkcs7.detached",
            "digestAlgorithm": "SHA-512",
            "certificateOrder": "RootFirst",
            "timestampMode": "SeparateDocTimeStamp",
            "includeSigningTime": false,
            "includeSigningCertificateV2": false,
            "removeCmsAlgorithmProtection": true,
            "forceSignatureAlgorithmOid": "1.2.840.113549.1.1.1",
            "embedRevocationData": false
        ]
        let config: [String: Any] = [
            "reason": reason,
            "location": "Ecuador",
            "subjectName": commonName,
            "sigPage": 0,
            "sigX": markOffset,
            "sigY": markOffset,
            "profile": profile
        ]
        let data = try JSONSerialization.data(withJSONObject: config, options: [.sortedKeys])
        return String(decoding: data, as: UTF8.self)
    }

    static func sign(pdf: Data, archive: Data, password: String, reason: String, commonName: String) throws -> Data {
        let config = try config(reason: reason, commonName: commonName)
        return try archive.withUnsafeBytes { bundle in
            try pdf.withUnsafeBytes { input -> Data in
                var output: UnsafeMutablePointer<UInt8>?
                var length = 0
                let result = datil_sign_memory(bundle.bindMemory(to: UInt8.self).baseAddress, bundle.count, password,
                    input.bindMemory(to: UInt8.self).baseAddress, input.count, config, &output, &length)
                defer { datil_free_sign_result(result); if let output { datil_free_buffer(output) } }
                guard datil_sign_result_success(result) != 0, let output, length > 0 else { throw CertificateKey.KeyError.crypto }
                return Data(bytes: output, count: length)
            }
        }
    }
}
#endif
