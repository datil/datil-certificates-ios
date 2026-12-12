import Foundation
import XCTest
import DatilCertificates

final class CertificateSessionTests: XCTestCase {
    func testDeliveryIsIndependentOfWebhook() throws {
        func progress(status: String, delivery: String) throws -> CertificateProgress.Step {
            let json = """
            {"reference_id":"sale","status":"\(status)","holder_delivery":{"status":"\(delivery)"}}
            """
            return try JSONDecoder().decode(CertificateProgress.self, from: Data(json.utf8)).step
        }
        XCTAssertEqual(try progress(status: "issued", delivery: "pending"), .awaitingFileConfirmation)
        XCTAssertEqual(try progress(status: "failed", delivery: "confirmed"), .complete)
        XCTAssertEqual(try progress(status: "opened", delivery: "pending"), .verification)
    }

    func testPinsTenantAndHandoffPath() throws {
        let path = "/certificate-requests/" + String(repeating: "a", count: 43)
        func session(_ url: String) throws -> CertificateSession {
            try CertificateSession(handoff: XCTUnwrap(URL(string: url)), partnerSlug: "tienda")
        }
        XCTAssertNoThrow(try session("https://tienda.datil.id" + path))
        for prefix in ["http://tienda.datil.id", "https://other.datil.id", "https://tienda.datil.id.example.org",
                       "https://user@tienda.datil.id", "https://tienda.datil.id:8443"] {
            XCTAssertThrowsError(try session(prefix + path))
        }
        XCTAssertThrowsError(try session("https://tienda.datil.id" + path + "?next=other"))
    }
}
