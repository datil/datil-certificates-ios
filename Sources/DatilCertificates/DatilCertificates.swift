#if os(iOS)
import CryptoKit
import DeviceCheck
import Foundation
import OSLog

let sdkLog = Logger(subsystem: "com.datil.certificates", category: "sdk")

/// The SDK's configuration: the publishable key of the app registered in the
/// partner workspace, and the partner's portal.
public enum DatilCertificates {
    public enum ConfigurationError: Error { case invalidPublishableKey, invalidPartner, notConfigured }

    struct Configuration {
        let publishableKey: String
        let partnerSlug: String
        let environment: CertificateSession.Environment
    }

    static var configuration: Configuration?

    /// Call once at launch. The publishable key is public: it works only from
    /// an authentic build of the app Apple attests for the registered Team ID
    /// and bundle ID.
    public static func configure(publishableKey: String, partnerSlug: String) throws {
        guard partnerSlug.range(of: #"^[a-z0-9]+(?:-[a-z0-9]+)*$"#, options: .regularExpression) != nil else {
            throw ConfigurationError.invalidPartner
        }
        let environment: CertificateSession.Environment
        if publishableKey.hasPrefix("dtl_pk_live_") {
            environment = .production
        } else if publishableKey.hasPrefix("dtl_pk_test_") {
            environment = .test
        } else {
            throw ConfigurationError.invalidPublishableKey
        }
        configuration = Configuration(publishableKey: publishableKey, partnerSlug: partnerSlug, environment: environment)
    }
}

/// What the app already knows about its signed-in customer. The SDK asks for
/// anything missing, and Datil verifies the person against the civil registry.
public struct CertificateCustomer: Equatable {
    public var nationalID: String
    public var email: String
    public var name: String?

    public init(nationalID: String, email: String, name: String? = nil) {
        self.nationalID = nationalID
        self.email = email
        self.name = name
    }
}

/// A certificate the partner gives to its signed-in customer, at no charge to
/// them. Datil charges it to the partner's balance and invoices the partner.
/// `reference` is the app's own id for the gift, unique per gift: a retry with
/// the same reference continues the same sale. The partner allows gifts for
/// the app in its portal.
public struct CertificateGift: Equatable {
    public var customer: CertificateCustomer
    public var reference: String

    public init(customer: CertificateCustomer, reference: String) {
        self.customer = customer
        self.reference = reference
    }
}

/// A certificate the app can sell and the amount it collects from its customer.
/// Datil invoices the customer for `totalCents`, in USD with tax included.
public struct CertificateQuote: Identifiable, Equatable, Decodable {
    public let plan: String?
    public let validity: String
    public let certType: String
    public let name: String
    public let duration: String
    public let netCents: Int
    public let taxCents: Int
    public let totalCents: Int
    public var id: String { plan ?? validity + certType }

    init(plan: String?, validity: String, certType: String, name: String, duration: String,
         netCents: Int, taxCents: Int, totalCents: Int) {
        self.plan = plan
        self.validity = validity
        self.certType = certType
        self.name = name
        self.duration = duration
        self.netCents = netCents
        self.taxCents = taxCents
        self.totalCents = totalCents
    }

    private enum CodingKeys: String, CodingKey {
        case plan, validity, name, duration
        case certType = "cert_type", netCents = "net_cents", taxCents = "tax_cents", totalCents = "total_cents"
    }
}

/// The end of a sale: the app's own collection reference, and whether the
/// customer saved the certificate.
public struct CertificateOutcome: Equatable {
    public let reference: String
    public let saved: Bool
}

/// Talks to the partner portal's SDK door. It proves the app with App Attest
/// and opens the sale; the ceremony continues on the same cookie session.
final class SaleClient {
    enum SaleError: Error { case unsupportedDevice, refused(String), unexpected }

    let configuration: DatilCertificates.Configuration
    let session: URLSession
    let portal: URL
    private var csrf: String?

    init(configuration: DatilCertificates.Configuration) {
        self.configuration = configuration
        let settings = URLSessionConfiguration.ephemeral
        settings.urlCache = nil
        settings.httpCookieAcceptPolicy = .onlyFromMainDocumentDomain
        session = URLSession(configuration: settings)
        portal = URL(string: "https://\(configuration.partnerSlug).datil.id")!
    }

    /// The products on sale, and whether the partner allows this app to give them away.
    func products() async throws -> (products: [CertificateQuote], gifts: Bool) {
        struct Response: Decodable { let products: [CertificateQuote]; let gifts: Bool? }
        _ = try await challenge()
        let response = try JSONDecoder().decode(Response.self, from: try await send(request("products")))
        return (response.products, response.gifts ?? false)
    }

    /// Opens the sale for `reference`, the app's id for the collection or the
    /// gift. A retry with the same reference returns the same sale.
    func open(reference: String, quote: CertificateQuote, customer: CertificateCustomer,
              gift: Bool = false) async throws -> SaleTransport.Grant {
        let challenge = try await challenge()
        var sale: [String: Any] = [
            "challenge": challenge, "reference": reference, "validity": quote.validity,
            "cert_type": quote.certType,
            "holder": ["national_id": customer.nationalID, "email": customer.email, "name": customer.name ?? ""]
        ]
        if let plan = quote.plan { sale["plan"] = plan }
        if gift { sale["gift"] = true } else { sale["collected_total_cents"] = quote.totalCents }
        let payload = String(decoding: try JSONSerialization.data(withJSONObject: sale, options: [.sortedKeys]), as: UTF8.self)
        var body: [String: Any] = ["payload": payload]
        if DCAppAttestService.shared.isSupported {
            let key = try await attestedKey(challenge: challenge)
            body["key_id"] = key
            body["assertion"] = try await assertion(key: key, payload: payload).base64EncodedString()
        } else if configuration.environment == .test {
            body["simulator"] = true
        } else {
            throw SaleError.unsupportedDevice
        }
        var req = try request("sales")
        req.httpMethod = "POST"
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        return try await JSONDecoder().decode(SaleTransport.Grant.self, from: send(req))
    }

    private func challenge() async throws -> String {
        struct Response: Decodable { let challenge, csrf: String }
        let response = try await JSONDecoder().decode(Response.self, from: send(request("challenge")))
        csrf = response.csrf
        return response.challenge
    }

    private var keyDefault: String { "com.datil.certificates.attest." + configuration.publishableKey }

    // One App Attest key per install; Apple certifies it once and every later
    // sale is signed with it.
    private func attestedKey(challenge: String) async throws -> String {
        if let stored = UserDefaults.standard.string(forKey: keyDefault) { return stored }
        let key = try await DCAppAttestService.shared.generateKey()
        let attestation = try await DCAppAttestService.shared.attestKey(key, clientDataHash: Data(SHA256.hash(data: Data(challenge.utf8))))
        var req = try request("devices")
        req.httpMethod = "POST"
        req.httpBody = try JSONSerialization.data(withJSONObject: [
            "key_id": key, "attestation": attestation.base64EncodedString(), "challenge": challenge
        ])
        _ = try await send(req)
        UserDefaults.standard.set(key, forKey: keyDefault)
        return key
    }

    private func assertion(key: String, payload: String) async throws -> Data {
        do {
            return try await DCAppAttestService.shared.generateAssertion(key, clientDataHash: Data(SHA256.hash(data: Data(payload.utf8))))
        } catch let error as DCError where error.code == .invalidKey {
            sdkLog.warning("App Attest key invalidated; clearing cached key for retry")
            UserDefaults.standard.removeObject(forKey: keyDefault)
            throw SaleError.refused("device_key_reset")
        } catch {
            sdkLog.error("App Attest assertion failed: \(error.localizedDescription, privacy: .public)")
            throw error
        }
    }

    private func request(_ resource: String) throws -> URLRequest {
        var req = URLRequest(url: portal.appendingPathComponent("sdk/v1").appendingPathComponent(resource))
        req.setValue(configuration.publishableKey, forHTTPHeaderField: "x-datil-app")
        req.setValue(CertificateDevice.userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if let csrf { req.setValue(csrf, forHTTPHeaderField: "x-csrf-token") }
        return req
    }

    private func send(_ request: URLRequest) async throws -> Data {
        var request = request
        request.setValue(CertificateDevice.userAgent, forHTTPHeaderField: "User-Agent")
        let (bytes, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw SaleError.unexpected }
        guard http.statusCode == 200 else {
            struct Refusal: Decodable { let error: String }
            let reason = (try? JSONDecoder().decode(Refusal.self, from: bytes).error) ?? "status_\(http.statusCode)"
            let path = request.url?.path ?? ""
            sdkLog.error("SDK request refused: \(request.httpMethod ?? "GET", privacy: .public) \(path, privacy: .public) -> HTTP \(http.statusCode) (\(reason, privacy: .public))")
            throw SaleError.refused(reason)
        }
        return bytes
    }
}

/// The sale an app already collected, or a gift it already gave, that has not
/// finished, kept so a restart resumes it instead of collecting again.
struct PendingSale: Codable, Equatable {
    let reference: String
    let quote: Quote
    let nationalID, email: String
    let name: String?
    let gift: Bool?

    struct Quote: Codable, Equatable {
        let plan: String?
        let validity, certType, name, duration: String
        let netCents, taxCents, totalCents: Int
    }

    init(reference: String, quote: CertificateQuote, customer: CertificateCustomer, gift: Bool = false) {
        self.reference = reference
        self.quote = Quote(plan: quote.plan, validity: quote.validity, certType: quote.certType, name: quote.name,
                           duration: quote.duration, netCents: quote.netCents, taxCents: quote.taxCents,
                           totalCents: quote.totalCents)
        nationalID = customer.nationalID
        email = customer.email
        name = customer.name
        self.gift = gift
    }

    var customer: CertificateCustomer { CertificateCustomer(nationalID: nationalID, email: email, name: name) }

    var certificateQuote: CertificateQuote {
        CertificateQuote(plan: quote.plan, validity: quote.validity, certType: quote.certType, name: quote.name,
                         duration: quote.duration, netCents: quote.netCents, taxCents: quote.taxCents,
                         totalCents: quote.totalCents)
    }

    static func key(_ configuration: DatilCertificates.Configuration) -> String {
        "com.datil.certificates.pending." + configuration.publishableKey
    }

    static func load(_ configuration: DatilCertificates.Configuration) -> PendingSale? {
        UserDefaults.standard.data(forKey: key(configuration)).flatMap { try? JSONDecoder().decode(PendingSale.self, from: $0) }
    }

    func save(_ configuration: DatilCertificates.Configuration) {
        UserDefaults.standard.set(try? JSONEncoder().encode(self), forKey: Self.key(configuration))
    }

    static func clear(_ configuration: DatilCertificates.Configuration) {
        UserDefaults.standard.removeObject(forKey: key(configuration))
    }
}
#endif
