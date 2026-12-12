#if os(iOS)
import SwiftUI

extension CertificateSession {
    init(transport: SaleTransport) { self.transport = transport }
}

/// The whole sale, native and on the device: the customer chooses a
/// certificate, the app collects through `collect` or gives it away, and the
/// SDK opens the sale with Datil and runs identity verification, issuance and
/// the saved copy.
///
/// `collect` charges the customer with the app's own payment flow and returns
/// the app's reference for that collection, unique per sale. Throw to stop
/// without a sale. Datil invoices the customer for `CertificateQuote.totalCents`.
///
/// `gift` gives the certificate to the app's signed-in customer at no charge
/// to them. Datil charges it to the partner's balance and invoices the partner.
///
/// A sale the app already collected or gave but did not finish resumes on the
/// next presentation, without collecting again.
public struct CertificateFlowView: View {
    private enum Payment {
        case collect((CertificateQuote) async throws -> String)
        case gift(reference: String)
    }

    private let customer: CertificateCustomer?
    private let appearance: CertificateAppearance
    private let payment: Payment
    private let finished: (CertificateOutcome) -> Void
    private let cancel: () -> Void

    @State private var stage: Stage = .loading
    @State private var products: [CertificateQuote] = []
    @State private var selected: CertificateQuote?
    @State private var nationalID = ""
    @State private var email = ""
    @State private var name = ""
    @State private var message = ""
    @State private var busy = false

    private enum Stage {
        case loading, choose, opening(PendingSale), ceremony(CertificateSession, PendingSale), failed
    }

    public init(customer: CertificateCustomer? = nil, appearance: CertificateAppearance = .init(),
                collect: @escaping (CertificateQuote) async throws -> String,
                onFinished: @escaping (CertificateOutcome) -> Void, onCancel: @escaping () -> Void) {
        self.customer = customer
        self.appearance = appearance
        payment = .collect(collect)
        finished = onFinished
        cancel = onCancel
    }

    public init(gift: CertificateGift, appearance: CertificateAppearance = .init(),
                onFinished: @escaping (CertificateOutcome) -> Void, onCancel: @escaping () -> Void) {
        customer = gift.customer
        self.appearance = appearance
        payment = .gift(reference: gift.reference)
        finished = onFinished
        cancel = onCancel
    }

    private var giving: Bool {
        if case .gift = payment { return true }
        return false
    }

    public var body: some View {
        Group {
            switch stage {
            case .loading, .opening:
                VStack(spacing: 16) {
                    ProgressView()
                    if case .opening = stage {
                        Text("Preparando tu certificado…").certificateText(.body, color: appearance.colors.textSecondary)
                    }
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            case .choose:
                chooser
            case let .ceremony(session, sale):
                CeremonyView(session: session, appearance: appearance) { saved in
                    if let configuration = DatilCertificates.configuration { PendingSale.clear(configuration) }
                    finished(CertificateOutcome(reference: sale.reference, saved: saved))
                } cancel: { cancel() }
            case .failed:
                VStack(alignment: .leading, spacing: 16) {
                    Text("No pudimos continuar").certificateText(.title)
                    Text(message.isEmpty ? "Revisa tu conexión e intenta de nuevo." : message)
                        .certificateText(.body, color: appearance.colors.textSecondary)
                    Button(appearance.retryTitle) { Task { await start() } }
                        .buttonStyle(CertificatePrimaryButtonStyle())
                    Button(appearance.closeTitle, action: cancel)
                        .buttonStyle(CertificateSecondaryButtonStyle())
                }
                .padding(.horizontal, appearance.layout.horizontalPadding)
                .padding(.vertical, 24)
                .frame(maxWidth: appearance.layout.maxContentWidth, alignment: .leading)
            }
        }
        .safeAreaInset(edge: .bottom) {
            Text(verbatim: "Con la tecnología de Datil")
                .certificateText(.footnote, color: appearance.colors.textTertiary)
                .padding(12)
        }
        .certificateRootTheme(appearance)
        .task { await start() }
    }

    private var chooser: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: appearance.layout.sectionSpacing) {
                    Text(appearance.title)
                        .certificateText(.largeTitle)
                        .accessibilityAddTraits(.isHeader)
                    ForEach(products) { product in
                        let isSelected = selected == product
                        Button { selected = product } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(product.name).certificateText(.headline)
                                    Text(product.duration).certificateText(.subheadline, color: appearance.colors.textSecondary)
                                }
                                Spacer()
                                Text(giving ? "Sin costo" : money(product.totalCents))
                                    .certificateText(.headline)
                                    .monospacedDigit()
                                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(isSelected ? appearance.colors.accent : appearance.colors.border)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .certificateCard(highlighted: isSelected)
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                    if !giving, customer?.nationalID.isEmpty ?? true {
                        TextField("Cédula", text: $nationalID).keyboardType(.numberPad).textContentType(.none)
                            .certificateInput()
                    }
                    if customer?.email.isEmpty ?? true {
                        TextField("Correo electrónico", text: $email).keyboardType(.emailAddress)
                            .textContentType(.emailAddress).textInputAutocapitalization(.never).autocorrectionDisabled()
                            .certificateInput()
                    }
                    Text(giving ? "Este certificado no tiene costo para ti."
                                : "Datil emite tu factura electrónica por este valor, con IVA incluido.")
                        .certificateText(.footnote, color: appearance.colors.textSecondary)
                    if !message.isEmpty {
                        Text(message).certificateText(.footnote, color: appearance.colors.error)
                    }
                    if !appearance.layout.pinPrimaryActionToBottom {
                        chooserActions
                    }
                }
                .padding(.horizontal, appearance.layout.horizontalPadding)
                .padding(.vertical, 24)
                .frame(maxWidth: appearance.layout.maxContentWidth, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            if appearance.layout.pinPrimaryActionToBottom {
                VStack(spacing: 8) {
                    Divider().overlay(appearance.colors.divider)
                    chooserActions
                        .padding(.horizontal, appearance.layout.horizontalPadding)
                        .padding(.top, 8)
                }
                .frame(maxWidth: appearance.layout.maxContentWidth)
            }
        }
    }

    @ViewBuilder
    private var chooserActions: some View {
        Button { Task { await proceed() } } label: {
            HStack(spacing: 8) {
                if busy { ProgressView().tint(appearance.colors.primaryButtonForeground) }
                Text(actionTitle)
            }
        }
        .buttonStyle(CertificatePrimaryButtonStyle())
        .disabled(busy || selected == nil || nationalID.count != 10 || !email.contains("@"))
        Button(appearance.cancelTitle, action: cancel)
            .buttonStyle(CertificateSecondaryButtonStyle())
            .disabled(busy)
    }

    private var actionTitle: String {
        guard let selected else { return "Elige un certificado" }
        return giving ? "Recibir mi certificado" : "Pagar \(money(selected.totalCents))"
    }

    @MainActor private func start() async {
        guard let configuration = DatilCertificates.configuration else {
            message = "La app no configuró el SDK de certificados."
            stage = .failed
            return
        }
        message = ""
        if let pending = PendingSale.load(configuration) {
            await open(pending, configuration: configuration)
            return
        }
        stage = .loading
        nationalID = customer?.nationalID ?? nationalID
        email = customer?.email ?? email
        name = customer?.name ?? name
        if giving, nationalID.count != 10 {
            message = "La app debe indicar la cédula de su cliente para regalar el certificado."
            stage = .failed
            return
        }
        do {
            let catalog = try await SaleClient(configuration: configuration).products()
            if giving, !catalog.gifts {
                message = "Esta app todavía no puede regalar certificados."
                stage = .failed
                return
            }
            products = catalog.products
            selected = products.count == 1 ? products.first : selected
            stage = products.isEmpty ? .failed : .choose
            if products.isEmpty { message = "No hay certificados disponibles en este momento." }
        } catch {
            sdkLog.error("Failed to load certificate catalog: \(String(describing: error), privacy: .public)")
            stage = .failed
        }
    }

    @MainActor private func proceed() async {
        guard let configuration = DatilCertificates.configuration, let quote = selected, !busy else { return }
        busy = true
        defer { busy = false }
        message = ""
        // A test sale takes only the test cédulas; say so before the app collects.
        if configuration.environment == .test, !nationalID.hasPrefix("000000000") {
            message = "En pruebas usa una cédula de prueba, como 0000000001."
            return
        }
        let buyer = CertificateCustomer(nationalID: nationalID, email: email.trimmingCharacters(in: .whitespaces),
                                        name: name.isEmpty ? nil : name)
        let reference: String
        switch payment {
        case let .gift(giftReference):
            reference = giftReference
        case let .collect(collect):
            do {
                reference = try await collect(quote)
            } catch {
                message = "No se completó el pago."
                return
            }
        }
        let pending = PendingSale(reference: reference, quote: quote, customer: buyer, gift: giving)
        pending.save(configuration)
        await open(pending, configuration: configuration)
    }

    @MainActor private func open(_ pending: PendingSale, configuration: DatilCertificates.Configuration) async {
        stage = .opening(pending)
        let client = SaleClient(configuration: configuration)
        let gift = pending.gift ?? false
        do {
            let grant = try await client.open(reference: pending.reference, quote: pending.certificateQuote,
                                              customer: pending.customer, gift: gift)
            let environment: CertificateSession.Environment = grant.environment == "test" ? .test : .production
            let transport = SaleTransport(grant: grant, session: client.session, portal: client.portal,
                                          environment: environment)
            stage = .ceremony(CertificateSession(transport: transport), pending)
        } catch SaleClient.SaleError.unsupportedDevice {
            message = "Este dispositivo no puede verificar la app. Usa un iPhone con la versión de la App Store."
            stage = .failed
        } catch SaleClient.SaleError.refused(let reason) where reason == "test_cedula_required" {
            PendingSale.clear(configuration)
            message = "En pruebas usa una cédula de prueba, como 0000000001."
            stage = .failed
        } catch SaleClient.SaleError.refused(let reason) where reason == "gifts_not_enabled" {
            PendingSale.clear(configuration)
            message = "Esta app todavía no puede regalar certificados."
            stage = .failed
        } catch SaleClient.SaleError.refused(let reason) where reason == "insufficient_balance" {
            message = "Tu certificado de regalo no está disponible en este momento. Intenta de nuevo más tarde."
            stage = .failed
        } catch SaleClient.SaleError.refused(let reason) where reason == "collection_reference_conflict" {
            message = gift ? "Este regalo ya se usó para otra solicitud. Contacta a soporte."
                           : "Este pago ya se usó para otra solicitud. Contacta a soporte."
            stage = .failed
        } catch {
            sdkLog.error("Failed to open certificate sale: \(String(describing: error), privacy: .public)")
            message = gift ? "No pudimos abrir tu certificado. Intenta de nuevo."
                           : "Tu pago está registrado. Intenta de nuevo para continuar con tu certificado."
            stage = .failed
        }
    }

    private func money(_ cents: Int) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencyCode = "USD"
        formatter.locale = Locale(identifier: "es_EC")
        return formatter.string(from: NSNumber(value: Double(cents) / 100)) ?? "$\(cents / 100)"
    }
}
#endif
