#if os(iOS)
import SwiftUI

struct Agreement: Decodable {
    let title, text, version, sha256: String
}

struct Consent: Decodable {
    let data, contract: Agreement
    let accepted: Bool
    let email: String?
}

final class SaleTransport: NSObject, URLSessionTaskDelegate, ObservableObject {
    struct Grant: Decodable { let order: UUID; let csrf: String; let environment: String? }
    private var grant: Grant?
    private let session: URLSession
    private let retailToken: String?
    private let handoff: URL

    let environment: CertificateSession.Environment

    /// The sale's order, once the handoff opened it.
    var order: UUID? { grant?.order }

    init(_ handoff: URL, environment: CertificateSession.Environment = .production, configuration: URLSessionConfiguration = .ephemeral) {
        self.retailToken = nil
        self.environment = environment
        self.handoff = handoff
        configuration.urlCache = nil
        session = URLSession(configuration: configuration)
    }

    /// A sale the SDK opened itself (`SaleClient`): the grant is already in hand and
    /// the ceremony runs on the session that opened it.
    init(grant: Grant, session: URLSession, portal: URL, environment: CertificateSession.Environment) {
        retailToken = nil
        self.environment = environment
        handoff = portal.appendingPathComponent("certificate-requests").appendingPathComponent("sdk")
        self.session = session
        self.grant = grant
    }

    init(retailToken: String) {
        self.retailToken = retailToken
        environment = .production
        handoff = URL(string: "https://datil.datil.id/api/native/certificates")!
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.urlCache = nil
        session = URLSession(configuration: configuration)
    }

    func post(_ path: String, body: [String: String] = [:]) async throws -> Data {
        var req = try await request(path)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONEncoder().encode(body)
        return try await send(req)
    }

    func get(_ path: String) async throws -> Data {
        try await send(request(path))
    }

    /// Posts a JSON body and answers the status code with the bytes, so a step
    /// can tell a refused attempt from a failed connection.
    func postJSON(_ path: String, _ body: [String: Any]) async throws -> (Int, Data) {
        var req = try await request(path)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        req.setValue(CertificateDevice.userAgent, forHTTPHeaderField: "User-Agent")
        let (bytes, response) = try await session.data(for: req, delegate: self)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        return (http.statusCode, bytes)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }

    private func send(_ request: URLRequest) async throws -> Data {
        var request = request
        request.setValue(CertificateDevice.userAgent, forHTTPHeaderField: "User-Agent")
        let (bytes, response) = try await session.data(for: request, delegate: self)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw URLError(.badServerResponse)
        }
        return bytes
    }

    private func request(_ resource: String = "consent") async throws -> URLRequest {
        if let retailToken {
            var req = URLRequest(url: handoff.appendingPathComponent(resource))
            req.setValue("Bearer " + retailToken, forHTTPHeaderField: "Authorization")
            return req
        }
        if grant == nil {
            var start = URLRequest(url: handoff)
            start.setValue("ios", forHTTPHeaderField: "x-datil-client")
            start.setValue(environment.rawValue, forHTTPHeaderField: "x-datil-environment")
            let opened = try await JSONDecoder().decode(Grant.self, from: send(start))
            guard (opened.environment ?? "production") == environment.rawValue else {
                throw URLError(.userAuthenticationRequired)
            }
            grant = opened
        }
        guard let grant else { throw URLError(.userAuthenticationRequired) }
        let path = handoff.deletingLastPathComponent().appendingPathComponent(environment == .test ? "testing" : "orders")
            .appendingPathComponent(grant.order.uuidString.lowercased()).appendingPathComponent(resource)
        var request = URLRequest(url: path)
        request.setValue(grant.csrf, forHTTPHeaderField: "x-csrf-token")
        return request
    }

    func documents() async throws -> Consent {
        let req = try await request()
        return try await JSONDecoder().decode(Consent.self, from: send(req))
    }

    struct Statement: Codable, Identifiable {
        let key, text: String
        var id: String { key }
    }

    func statements() async throws -> [Statement] {
        struct Response: Decodable { let statements: [Statement] }
        let req = try await request("delivery")
        return try await JSONDecoder().decode(Response.self, from: send(req)).statements
    }

    func confirmDelivery(serial: String, statements: [Statement]) async throws {
        struct Receipt: Decodable { let delivered: Bool }
        var req = try await request("delivery")
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: [
            "serial": serial, "file_checked": true,
            "accepted": statements.map { ["key": $0.key, "text": $0.text] }
        ])
        guard try await JSONDecoder().decode(Receipt.self, from: send(req)).delivered else {
            throw URLError(.badServerResponse)
        }
    }

    func accept(_ consent: Consent) async throws {
        var req = try await request()
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        func evidence(_ agreement: Agreement) -> [String: Any] {
            ["version": agreement.version, "sha256": agreement.sha256, "accepted": true]
        }
        req.httpBody = try JSONSerialization.data(withJSONObject: [
            "data": evidence(consent.data), "contract": evidence(consent.contract)
        ])
        struct Receipt: Decodable { let accepted: Bool }
        guard try await JSONDecoder().decode(Receipt.self, from: send(req)).accepted else {
            throw URLError(.badServerResponse)
        }
    }
}

public struct CertificateConsentView: View {
    private let appearance: CertificateAppearance
    private let onAccepted: () -> Void
    @StateObject private var transport: SaleTransport
    @State private var consent: Consent?
    @State private var editingEmail = false
    @State private var email = ""
    @State private var address = ""
    @State private var sent = false
    @State private var code = ""
    @State private var emailMessage = ""
    @State private var dataAccepted = false
    @State private var contractAccepted = false
    @State private var busy = false
    @State private var failed = false

    public init(session: CertificateSession, appearance: CertificateAppearance = .init(),
                onAccepted: @escaping () -> Void) {
        _transport = StateObject(wrappedValue: session.transport)
        self.appearance = appearance
        self.onAccepted = onAccepted
    }

    public var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: appearance.layout.sectionSpacing) {
                    Text(appearance.title)
                        .certificateText(.largeTitle)
                        .accessibilityAddTraits(.isHeader)
                    Text(appearance.introduction)
                        .certificateText(.body, color: appearance.colors.textSecondary)
                    if let consent {
                        if consent.email != nil {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("Correo del certificado").certificateText(.headline)
                                if editingEmail {
                                    TextField("Correo electrónico", text: $address)
                                        .textInputAutocapitalization(.never).keyboardType(.emailAddress)
                                        .autocorrectionDisabled().disabled(sent || busy)
                                        .certificateInput()
                                    if sent {
                                        TextField("Código de seis dígitos", text: $code)
                                            .keyboardType(.numberPad).textContentType(.oneTimeCode)
                                            .certificateInput()
                                    }
                                    Button(sent ? "Verificar código" : "Enviar código") {
                                        Task { await updateEmail() }
                                    }
                                    .buttonStyle(CertificatePrimaryButtonStyle())
                                    .disabled(busy || (sent ? code.count != 6 : address.isEmpty))
                                    Button(appearance.cancelTitle) { resetEmail() }
                                        .buttonStyle(CertificateSecondaryButtonStyle())
                                        .disabled(busy)
                                    if !emailMessage.isEmpty {
                                        Text(emailMessage).certificateText(.footnote, color: appearance.colors.textSecondary)
                                    }
                                } else {
                                    HStack {
                                        Text(verbatim: email).certificateText(.body)
                                        Spacer()
                                        Button("Cambiar correo") {
                                            address = email
                                            editingEmail = true
                                        }
                                        .certificateText(.subheadline, color: appearance.colors.link)
                                        .disabled(busy)
                                    }
                                }
                            }
                            .certificateCard()
                        }
                        agreement(consent.data, accepted: $dataAccepted)
                        agreement(consent.contract, accepted: $contractAccepted)
                        if !appearance.layout.pinPrimaryActionToBottom {
                            continueAction(consent)
                        }
                    }
                    if busy { ProgressView() }
                    if failed {
                        Text("No se pudo confirmar el estado de la solicitud.")
                            .certificateText(.footnote, color: appearance.colors.error)
                        Button(appearance.retryTitle) { Task { await load() } }
                            .buttonStyle(CertificatePrimaryButtonStyle())
                            .disabled(busy)
                    }
                }
                .padding(.horizontal, appearance.layout.horizontalPadding)
                .padding(.vertical, 24)
                .frame(maxWidth: appearance.layout.maxContentWidth, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            if let consent, appearance.layout.pinPrimaryActionToBottom {
                VStack(spacing: 10) {
                    Divider().overlay(appearance.colors.divider)
                    continueAction(consent)
                        .padding(.horizontal, appearance.layout.horizontalPadding)
                        .padding(.top, 8)
                }
                .frame(maxWidth: appearance.layout.maxContentWidth)
            }
            Text(verbatim: "Con la tecnología de Datil")
                .certificateText(.footnote, color: appearance.colors.textTertiary)
                .padding(.vertical, 10)
        }
        .certificateRootTheme(appearance)
        .task { await load() }
    }

    @ViewBuilder
    private func continueAction(_ consent: Consent) -> some View {
        Button(appearance.continueTitle) { Task { await accept(consent) } }
            .buttonStyle(CertificatePrimaryButtonStyle())
            .disabled(busy || editingEmail || !dataAccepted || !contractAccepted)
    }

    private func resetEmail() {
        editingEmail = false
        code = ""
        sent = false
        emailMessage = ""
    }

    @MainActor private func updateEmail() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            if sent {
                struct Verified: Decodable { let email: String }
                let data = try await transport.post("email", body: ["code": code])
                email = try JSONDecoder().decode(Verified.self, from: data).email
                resetEmail()
            } else {
                _ = try await transport.post("email", body: ["email": address])
                sent = true
                emailMessage = "Revisa tu nuevo correo."
            }
        } catch {
            emailMessage = sent ? "Revisa el código o solicita otro." : "No pudimos enviar el código. Revisa el correo e intenta de nuevo."
        }
    }

    private func agreement(_ document: Agreement, accepted: Binding<Bool>) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            DisclosureGroup {
                Text(verbatim: document.text)
                    .certificateText(.footnote, color: appearance.colors.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 6)
            } label: {
                Text(document.title).certificateText(.headline)
            }
            Text("Versión \(document.version)").certificateText(.caption, color: appearance.colors.textTertiary)
            Toggle(isOn: accepted) {
                Text("Acepto el documento «\(document.title)»")
                    .certificateText(.subheadline)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .certificateCard()
    }

    @MainActor private func load() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        failed = false
        consent = nil
        dataAccepted = false
        contractAccepted = false
        do {
            let response = try await transport.documents()
            email = response.email ?? ""
            if response.accepted { onAccepted() } else { consent = response }
        } catch { failed = true }
    }

    @MainActor private func accept(_ documents: Consent) async {
        guard !busy, dataAccepted, contractAccepted else { return }
        busy = true
        defer { busy = false }
        do {
            try await transport.accept(documents)
            onAccepted()
        } catch {
            consent = nil
            failed = true
        }
    }
}
#endif
