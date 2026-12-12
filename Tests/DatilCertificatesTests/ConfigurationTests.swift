#if os(iOS)
@testable import DatilCertificates
import XCTest

final class ConfigurationTests: XCTestCase {
    func testThePublishableKeyNamesTheEnvironment() throws {
        try DatilCertificates.configure(publishableKey: "dtl_pk_live_abc", partnerSlug: "tienda")
        XCTAssertEqual(DatilCertificates.configuration?.environment, .production)
        try DatilCertificates.configure(publishableKey: "dtl_pk_test_abc", partnerSlug: "tienda")
        XCTAssertEqual(DatilCertificates.configuration?.environment, .test)
    }

    func testAServerKeyOrAnotherHostIsRefused() {
        XCTAssertThrowsError(try DatilCertificates.configure(publishableKey: "dtl_live_secret", partnerSlug: "tienda"))
        XCTAssertThrowsError(try DatilCertificates.configure(publishableKey: "dtl_pk_live_abc", partnerSlug: "evil.com/x"))
    }

    func testACollectedSaleSurvivesARestart() throws {
        try DatilCertificates.configure(publishableKey: "dtl_pk_test_resume", partnerSlug: "tienda")
        let configuration = try XCTUnwrap(DatilCertificates.configuration)
        let quote = CertificateQuote(plan: "t_1y", validity: "y1", certType: "persona_natural", name: "Firma 1 año",
                                     duration: "1 año", netCents: 1800, taxCents: 270, totalCents: 2070)
        let customer = CertificateCustomer(nationalID: "0912345678", email: "cliente@example.com")
        PendingSale(reference: "T-1", quote: quote, customer: customer).save(configuration)
        let pending = try XCTUnwrap(PendingSale.load(configuration))
        XCTAssertEqual(pending.reference, "T-1")
        XCTAssertEqual(pending.certificateQuote, quote)
        XCTAssertEqual(pending.customer, customer)
        PendingSale.clear(configuration)
        XCTAssertNil(PendingSale.load(configuration))
    }

    func testAGiftResumesAsAGiftAndAnEarlierSaleAsACollection() throws {
        try DatilCertificates.configure(publishableKey: "dtl_pk_test_gift", partnerSlug: "tienda")
        let configuration = try XCTUnwrap(DatilCertificates.configuration)
        let quote = CertificateQuote(plan: nil, validity: "y1", certType: "persona_natural", name: "Firma 1 año",
                                     duration: "1 año", netCents: 1800, taxCents: 270, totalCents: 2070)
        let customer = CertificateCustomer(nationalID: "0000000001", email: "cliente@example.com")
        PendingSale(reference: "G-1", quote: quote, customer: customer, gift: true).save(configuration)
        XCTAssertEqual(PendingSale.load(configuration)?.gift, true)

        let earlier = #"{"reference":"T-2","nationalID":"0000000001","email":"cliente@example.com","quote":{"validity":"y1","certType":"persona_natural","name":"Firma","duration":"1 año","netCents":1800,"taxCents":270,"totalCents":2070}}"#
        UserDefaults.standard.set(Data(earlier.utf8), forKey: PendingSale.key(configuration))
        let resumed = try XCTUnwrap(PendingSale.load(configuration))
        XCTAssertEqual(resumed.reference, "T-2")
        XCTAssertNil(resumed.gift)
        PendingSale.clear(configuration)
    }
}
#endif
