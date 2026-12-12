#if os(iOS)
@testable import DatilCertificates
import XCTest
import datil

final class AgreementSignatureTests: XCTestCase {
    private struct Verification: Decodable {
        struct Signature: Decodable {
            let page: Int
            let xPt, yPt, widthPt, heightPt: Double
            let visibleAppearance, integrityOk: Bool
            let subFilter: String
        }
        let signatures: [Signature]
    }

    func testTheHolderSignsAnAgreementAsTheBrowserDoes() throws {
        _ = datil_init(nil)
        let key = try bytes(datil_generate_ec_keypair())
        let certificate = try key.withUnsafeBytes { raw in
            try bytes(datil_generate_self_signed_cert(raw.bindMemory(to: UInt8.self).baseAddress, raw.count,
                                                      #"{"cn":"MARIA JOSE PEREZ LOPEZ","c":"EC"}"#, 1))
        }
        let chain = "-----BEGIN CERTIFICATE-----\n"
            + certificate.base64EncodedString(options: [.lineLength64Characters, .endLineWithLineFeed])
            + "\n-----END CERTIFICATE-----\n"
        let password = "clave-de-prueba"
        let archive = try CertificateKey.archive(key: key, certificate: certificate, password: password,
                                                 name: "Datil Certificate - MARIA JOSE PEREZ LOPEZ",
                                                 profile: "compatible", chain: chain)

        let signed = try AgreementSignature.sign(pdf: Self.onePagePDF(), archive: archive, password: password,
                                                 reason: "Aceptación del contrato de servicios de certificación",
                                                 commonName: "MARIA JOSE PEREZ LOPEZ")

        let report = try signed.withUnsafeBytes { pdf -> Verification in
            guard let result = datil_verify_memory(pdf.bindMemory(to: UInt8.self).baseAddress, pdf.count) else {
                throw CertificateKey.KeyError.crypto
            }
            defer { datil_free_verify_result(result) }
            return try JSONDecoder().decode(Verification.self, from: Data(String(cString: datil_verify_result_json(result)).utf8))
        }
        let signature = try XCTUnwrap(report.signatures.first)
        XCTAssertEqual(report.signatures.count, 1)
        XCTAssertTrue(signature.integrityOk)
        XCTAssertTrue(signature.visibleAppearance)
        XCTAssertEqual(signature.subFilter, "adbe.pkcs7.detached")
        XCTAssertEqual(signature.page, 1)
        XCTAssertEqual(signature.xPt, AgreementSignature.markOffset, accuracy: 0.75)
        XCTAssertEqual(signature.yPt, AgreementSignature.markOffset, accuracy: 0.75)
        XCTAssertEqual(signature.widthPt, 150, accuracy: 0.75)
        XCTAssertEqual(signature.heightPt, 48, accuracy: 0.75)
    }

    private func bytes(_ result: OpaquePointer?) throws -> Data {
        guard let result else { throw CertificateKey.KeyError.crypto }
        defer { datil_free_pki_result(result) }
        guard datil_pki_result_success(result) != 0, let start = datil_pki_result_data(result) else {
            throw CertificateKey.KeyError.crypto
        }
        return Data(bytes: start, count: datil_pki_result_data_len(result))
    }

    /// An A4 page with no content, with a correct cross-reference table.
    private static func onePagePDF() -> Data {
        let objects = [
            "<< /Type /Catalog /Pages 2 0 R >>",
            "<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
            "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595.28 841.89] /Resources << >> >>"
        ]
        var body = "%PDF-1.7\n"
        var offsets: [Int] = []
        for (index, object) in objects.enumerated() {
            offsets.append(body.utf8.count)
            body += "\(index + 1) 0 obj\n\(object)\nendobj\n"
        }
        let xref = body.utf8.count
        body += "xref\n0 \(objects.count + 1)\n0000000000 65535 f \n"
        for offset in offsets { body += String(format: "%010d 00000 n \n", offset) }
        body += "trailer\n<< /Size \(objects.count + 1) /Root 1 0 R >>\nstartxref\n\(xref)\n%%EOF\n"
        return Data(body.utf8)
    }
}
#endif
