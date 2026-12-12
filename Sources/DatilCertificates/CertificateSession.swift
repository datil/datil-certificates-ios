import Foundation
#if os(iOS)
import UIKit
import SwiftUI
import datil
#endif

/// The hosted URL returned to the partner's backend by Datil's certificate requests API.
public struct CertificateSession {
    public enum SessionError: Error { case invalidHandoff }
    #if os(iOS)
    let transport: SaleTransport
    #endif

    #if os(iOS)
    init(retailToken: String) { transport = SaleTransport(retailToken: retailToken) }

    @_spi(Sample) public init(offlineProtocol: URLProtocol.Type) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [offlineProtocol]
        transport = SaleTransport(URL(string: "https://sample.invalid/certificate-requests/example")!,
                                  configuration: configuration)
    }
    #endif

    public enum Environment: String { case production, test }

    public init(handoff: URL, partnerSlug: String, environment: Environment = .production) throws {
        let parts = URLComponents(url: handoff, resolvingAgainstBaseURL: false)
        guard partnerSlug.range(of: #"^[a-z0-9]+(?:-[a-z0-9]+)*$"#, options: .regularExpression) != nil,
              parts?.scheme == "https", parts?.host == "\(partnerSlug).datil.id",
              parts?.user == nil, parts?.password == nil, parts?.port == nil,
              parts?.query == nil, parts?.fragment == nil,
              parts?.percentEncodedPath.range(of: #"^/certificate-requests/[A-Za-z0-9_-]{43}$"#,
                                               options: .regularExpression) != nil else {
            throw SessionError.invalidHandoff
        }
        #if os(iOS)
        transport = SaleTransport(handoff, environment: environment)
        #endif
    }
}

#if os(iOS)
struct CertificatePasswordFields: View {
    @Environment(\.certificateAppearance) private var appearance
    @Binding var password: String
    @Binding var confirmation: String
    var body: some View {
        let mismatch = !confirmation.isEmpty && confirmation != password
        VStack(alignment: .leading, spacing: 12) {
            Text("Crea una contraseña de al menos ocho caracteres. La necesitarás para usar la firma.")
                .certificateText(.body, color: appearance.colors.textSecondary)
            SecureField("Contraseña", text: $password)
                .textContentType(.newPassword)
                .certificateInput()
            SecureField("Repite tu contraseña", text: $confirmation)
                .textContentType(.newPassword)
                .certificateInput(hasError: mismatch)
            if mismatch {
                Text("Las contraseñas deben coincidir.")
                    .certificateText(.footnote, color: appearance.colors.error)
            }
        }
    }
}

struct CertificatePasswordPreparation: View {
    @Environment(\.certificateAppearance) private var appearance
    let finish: (String?) -> Void
    @State private var password = ""
    @State private var confirmation = ""
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: appearance.layout.sectionSpacing) {
                Image(systemName: "lock.shield").font(.largeTitle).foregroundStyle(appearance.colors.accent)
                Text(appearance.issuanceStepTitle).certificateText(.largeTitle)
                CertificatePasswordFields(password: $password, confirmation: $confirmation)
                Button { finish(password) } label: {
                    Text("Continuar al pago")
                }
                .buttonStyle(CertificatePrimaryButtonStyle())
                .disabled(password.count < 8 || password.utf8.contains(0) || password != confirmation)
                Button("Volver") { finish(nil) }
                    .buttonStyle(CertificateSecondaryButtonStyle())
            }
            .frame(maxWidth: appearance.layout.maxContentWidth, alignment: .leading)
            .padding(.horizontal, appearance.layout.horizontalPadding)
            .padding(.vertical, 24)
        }.safeAreaInset(edge: .bottom) {
            Text(verbatim: "Con la tecnología de Datil")
                .certificateText(.footnote, color: appearance.colors.textTertiary)
                .padding(12)
        }
    }
}

/// Runs the key ceremony and signs the instruments with the issued certificate on this device.
public struct CertificateIssuanceView: View {
    private let session: CertificateSession
    private let appearance: CertificateAppearance
    private let completed: () -> Void
    private let cancel: () -> Void
    private var confirmedArchive: ((Data, String, String) -> Void)?
    private var hasPreparedPassword = false
    @State private var password = ""
    @State private var confirmation = ""
    @State private var busy = false
    @State private var failed = false
    @State private var delivery: Delivery?

    private struct Delivery { let serial, filename: String; let bytes: Data }
    private struct Issued: Decodable {
        let certificate_serial, certificate_pem, certificate_chain_pem: String
    }
    private struct Instrument: Decodable {
        let key, version, reason, pdf_base64: String
    }

    public init(session: CertificateSession, appearance: CertificateAppearance = .init(),
                onConfirmed: @escaping () -> Void, onCancel: @escaping () -> Void) {
        self.session = session
        self.appearance = appearance
        completed = onConfirmed
        cancel = onCancel
    }

    init(session: CertificateSession, preparedPassword: String?, confirmedArchive: @escaping (Data, String, String) -> Void, onConfirmed: @escaping () -> Void, onCancel: @escaping () -> Void) {
        self.init(session: session, onConfirmed: onConfirmed, onCancel: onCancel)
        self.confirmedArchive = confirmedArchive
        if let password = preparedPassword {
            _password = State(initialValue: password)
            _confirmation = State(initialValue: password)
            hasPreparedPassword = true
        }
    }

    public var body: some View {
        if let delivery {
            CertificateSaveView(session: session, serial: delivery.serial, encryptedPKCS12: delivery.bytes,
                                filename: delivery.filename, appearance: appearance) {
                confirmedArchive?(delivery.bytes, delivery.filename, password)
                password = ""
                completed()
            }
        } else {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: appearance.layout.sectionSpacing) {
                        Image(systemName: "lock.shield").font(.largeTitle).foregroundStyle(appearance.colors.accent)
                        Text(hasPreparedPassword ? "Emite tu certificado" : appearance.issuanceStepTitle)
                            .certificateText(.largeTitle).accessibilityAddTraits(.isHeader)
                        if hasPreparedPassword {
                            Text("Tu identidad está verificada. Usaremos la contraseña que elegiste para proteger el archivo.")
                                .certificateText(.body, color: appearance.colors.textSecondary)
                        } else {
                            CertificatePasswordFields(password: $password, confirmation: $confirmation)
                        }
                        if failed {
                            Text("No se pudo completar la emisión. Reintenta con esta solicitud en el mismo dispositivo.")
                                .certificateText(.footnote, color: appearance.colors.error)
                        }
                        if !appearance.layout.pinPrimaryActionToBottom {
                            issuanceActions
                        }
                    }
                    .frame(maxWidth: appearance.layout.maxContentWidth, alignment: .leading)
                    .padding(.horizontal, appearance.layout.horizontalPadding)
                    .padding(.vertical, 24)
                    .frame(maxWidth: .infinity)
                }
                if appearance.layout.pinPrimaryActionToBottom {
                    VStack(spacing: 8) {
                        Divider().overlay(appearance.colors.divider)
                        issuanceActions
                            .padding(.horizontal, appearance.layout.horizontalPadding)
                            .padding(.top, 8)
                    }
                    .frame(maxWidth: appearance.layout.maxContentWidth)
                }
            }
            .safeAreaInset(edge: .bottom) {
                Text(verbatim: "Con la tecnología de Datil")
                    .certificateText(.footnote, color: appearance.colors.textTertiary)
                    .padding(12)
            }
            .certificateRootTheme(appearance)
        }
    }

    @ViewBuilder
    private var issuanceActions: some View {
        Button {
            busy = true
            Task {
                do {
                    delivery = try await issue(password)
                    if confirmedArchive == nil { password = "" }
                    confirmation = ""
                } catch { failed = true }
                busy = false
            }
        } label: {
            HStack(spacing: 8) {
                if busy { ProgressView().tint(appearance.colors.primaryButtonForeground) }
                Text(busy ? "Emitiendo…" : "Emitir mi certificado")
            }
        }
        .buttonStyle(CertificatePrimaryButtonStyle())
        .disabled(busy || password.count < 8 || password != confirmation || password.utf8.contains(0))
        Button(appearance.closeTitle, action: cancel)
            .buttonStyle(CertificateSecondaryButtonStyle())
            .disabled(busy)
    }

    private func issue(_ password: String) async throws -> Delivery {
        let transport = session.transport
        let opened = try await transport.post("ceremony")
        guard let envelope = try JSONSerialization.jsonObject(with: opened) as? [String: Any],
              let rawId = envelope["order_id"] as? String, let id = UUID(uuidString: rawId),
              let payload = envelope["payload"] as? [String: Any],
              let name = payload["friendly_name"] as? String, let filename = payload["filename"] as? String,
              let profile = payload["profile"] as? String,
              let rawInstruments = payload["agreements"] as? [[String: Any]], !rawInstruments.isEmpty
        else { throw URLError(.cannotParseResponse) }
        let instruments = try JSONDecoder().decode([Instrument].self, from: JSONSerialization.data(withJSONObject: rawInstruments))
        let key = CertificateKey(order: id)
        var subject = payload.compactMapValues { $0 as? String }
        subject["legacy_is_organization"] = (payload["legacy_is_organization"] as? Bool) == true ? "true" : "false"
        let csr = try key.certificateRequest(subject: subject)
        let pem = "-----BEGIN CERTIFICATE REQUEST-----\n" + csr.base64EncodedString(options: [.lineLength64Characters, .endLineWithLineFeed]) + "\n-----END CERTIFICATE REQUEST-----\n"
        let issued = try await JSONDecoder().decode(Issued.self, from: transport.post("issue", body: ["csr_pem": pem]))
        let leaf = issued.certificate_pem.components(separatedBy: .newlines).filter { !$0.hasPrefix("-----") }.joined()
        guard let certificate = Data(base64Encoded: leaf) else { throw URLError(.cannotDecodeContentData) }
        let archive = try key.issuedArchive(certificate: certificate, password: password, name: name,
                                            profile: profile, chain: issued.certificate_chain_pem)
        for instrument in instruments {
            guard let pdf = Data(base64Encoded: instrument.pdf_base64) else { throw URLError(.cannotDecodeContentData) }
            let signed = try AgreementSignature.sign(pdf: pdf, archive: archive, password: password,
                                                     reason: instrument.reason, commonName: subject["cn"] ?? "")
            _ = try await transport.post("agreement", body: ["key": instrument.key, "version": instrument.version,
                                                             "pdf_base64": signed.base64EncodedString()])
        }
        return Delivery(serial: issued.certificate_serial, filename: filename, bytes: archive)
    }
}
#endif
