#if os(iOS)
import SwiftUI

/// The ceremony of an opened sale, one step at a time, as Datil's status
/// names it: the step comes from the server after every action, so a resumed
/// sale lands where the customer left it. A test sale runs the same steps; its
/// test cédula decides each outcome, and its certificate is made on the device.
struct CeremonyView: View {
    let session: CertificateSession
    let appearance: CertificateAppearance
    let finished: (Bool) -> Void
    let cancel: () -> Void

    @State private var status: Status?
    @State private var failed = false

    struct Status: Decodable {
        struct NameOption: Decodable, Identifiable {
            let id: String
            let first_name: String?
            let last_name: String?
            let second_last_name: String?
        }
        let identity_step: String
        let geolocation: Bool
        let declaration_scoring: Bool
        let supported: Bool?
        let document_suffix: String?
        let name_options: [NameOption]?
    }

    var body: some View {
        Group {
            if let status {
                step(status)
            } else if failed {
                VStack(alignment: .leading, spacing: 16) {
                    Text("No se pudo cargar tu solicitud.").certificateText(.title)
                    Button(appearance.retryTitle) { Task { await reload() } }
                        .buttonStyle(CertificatePrimaryButtonStyle())
                    Button(appearance.closeTitle, action: cancel)
                        .buttonStyle(CertificateSecondaryButtonStyle())
                }
                .padding(.horizontal, appearance.layout.horizontalPadding)
                .padding(.vertical, 24)
                .frame(maxWidth: appearance.layout.maxContentWidth, alignment: .leading)
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .certificateRootTheme(appearance)
        .task { await reload() }
    }

    @ViewBuilder private func step(_ status: Status) -> some View {
        if status.supported == false {
            Message(title: "No podemos emitir este certificado aquí",
                    text: "La verificación en la app es para personas naturales con cédula ecuatoriana. Contacta a la entidad que te vendió el certificado.",
                    action: ("Cerrar", cancel))
        } else {
            switch status.identity_step {
            case "phone": PhoneStep(session: session, done: advance)
            case "consent": CertificateConsentView(session: session, appearance: appearance, onAccepted: advance)
            case "registry": RegistryStep(session: session, suffix: status.document_suffix ?? "", done: advance)
            case "liveness": LivenessStep(session: session, locate: status.geolocation, done: advance)
            case "declaration":
                if status.declaration_scoring {
                    Waiting(text: "Estamos revisando tu declaración.", poll: advance)
                } else {
                    DeclarationStep(session: session, done: advance)
                }
            case "confirm_name": NameStep(session: session, options: status.name_options ?? [], done: advance)
            case "review": Waiting(text: "Datil está revisando tu solicitud. Te avisaremos por correo.", poll: advance)
            case "verified":
                if session.transport.environment == .test {
                    TestIssuance(session: session, appearance: appearance) { finished(true) }
                } else {
                    CertificateIssuanceView(session: session, appearance: appearance,
                                            onConfirmed: { finished(true) }, onCancel: cancel)
                }
            case "rejected":
                Message(title: "No pudimos aprobar tu solicitud",
                        text: "Datil te escribió a tu correo. Si tienes dudas, contacta a quien te vendió el certificado.",
                        action: ("Cerrar", { finished(false) }))
            case "closed":
                Message(title: "Esta solicitud ya no está activa",
                        text: "Si tienes dudas, contacta a quien te vendió el certificado.",
                        action: ("Cerrar", { finished(false) }))
            case "delivered":
                Message(title: "Tu certificado está listo", text: "Ya guardaste tu certificado.",
                        action: ("Terminar", { finished(true) }))
            default:
                Waiting(text: "Estamos preparando el siguiente paso.", poll: advance)
            }
        }
    }

    private func advance() { Task { await reload() } }

    @MainActor private func reload() async {
        failed = false
        do {
            status = try await JSONDecoder().decode(Status.self, from: session.transport.get("status"))
        } catch {
            status = nil
            failed = true
        }
    }
}

struct Message: View {
    @Environment(\.certificateAppearance) private var appearance
    let title, text: String
    let action: (String, () -> Void)
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(title).certificateText(.title).accessibilityAddTraits(.isHeader)
            Text(text).certificateText(.body, color: appearance.colors.textSecondary)
            Button(action.0, action: action.1).buttonStyle(CertificatePrimaryButtonStyle())
        }
        .padding(.horizontal, appearance.layout.horizontalPadding)
        .padding(.vertical, 24)
        .frame(maxWidth: appearance.layout.maxContentWidth, alignment: .leading)
    }
}

struct Waiting: View {
    @Environment(\.certificateAppearance) private var appearance
    let text: String
    let poll: () -> Void
    var body: some View {
        VStack(spacing: 16) {
            ProgressView()
            Text(text).certificateText(.body, color: appearance.colors.textSecondary).multilineTextAlignment(.center)
        }
        .padding(.horizontal, appearance.layout.horizontalPadding)
        .padding(.vertical, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task {
            try? await Task.sleep(nanoseconds: 10_000_000_000)
            poll()
        }
    }
}

/// The step's card: a title, its fields and one action.
struct StepScreen<Fields: View>: View {
    @Environment(\.certificateAppearance) private var appearance
    let title: String
    let text: String
    let actionTitle: String
    let enabled: Bool
    let busy: Bool
    let message: String
    let action: () -> Void
    @ViewBuilder let fields: () -> Fields

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: appearance.layout.sectionSpacing) {
                    Text(title).certificateText(.largeTitle).accessibilityAddTraits(.isHeader)
                    Text(text).certificateText(.body, color: appearance.colors.textSecondary)
                    fields()
                    if !message.isEmpty {
                        Text(message).certificateText(.footnote, color: appearance.colors.error)
                    }
                    if !appearance.layout.pinPrimaryActionToBottom {
                        primaryButton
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
                    primaryButton
                        .padding(.horizontal, appearance.layout.horizontalPadding)
                        .padding(.top, 8)
                }
                .frame(maxWidth: appearance.layout.maxContentWidth)
            }
        }
    }

    @ViewBuilder
    private var primaryButton: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if busy { ProgressView().tint(appearance.colors.primaryButtonForeground) }
                Text(actionTitle)
            }
        }
        .buttonStyle(CertificatePrimaryButtonStyle())
        .disabled(!enabled || busy)
    }
}

struct Field: ViewModifier {
    func body(content: Content) -> some View {
        content.certificateInput()
    }
}

struct PhoneStep: View {
    @Environment(\.certificateAppearance) private var appearance
    let session: CertificateSession
    let done: () -> Void
    @State private var phone = ""
    @State private var code = ""
    @State private var challenge: String?
    @State private var testCode: String?
    @State private var busy = false
    @State private var message = ""

    var body: some View {
        StepScreen(title: appearance.phoneStepTitle,
                   text: challenge == nil ? "Te enviaremos un código por SMS."
                       : testCode.map { "Ambiente de pruebas: no se envía SMS. El código es \($0)." } ?? "Escribe el código que te enviamos.",
                   actionTitle: challenge == nil ? "Enviar código" : "Confirmar",
                   enabled: challenge == nil ? phone.count >= 9 : code.count == 6, busy: busy, message: message,
                   action: { Task { await submit() } }) {
            if challenge == nil {
                TextField("Celular", text: $phone).keyboardType(.phonePad).textContentType(.telephoneNumber).modifier(Field())
            } else {
                TextField("Código de seis dígitos", text: $code).keyboardType(.numberPad)
                    .textContentType(.oneTimeCode).modifier(Field())
                Button("Cambiar número") { challenge = nil; code = "" }
            }
        }
    }

    @MainActor private func submit() async {
        busy = true
        defer { busy = false }
        message = ""
        do {
            if let challenge {
                let (status, _) = try await session.transport.postJSON("identity", ["challenge": challenge, "code": code])
                if status == 200 { done() } else { message = "Revisa el código o pide otro." }
            } else {
                let (status, data) = try await session.transport.postJSON("identity", ["phone": phone])
                struct Sent: Decodable { let challenge: String; let code: String? }
                if status == 200, let sent = try? JSONDecoder().decode(Sent.self, from: data) {
                    challenge = sent.challenge
                    testCode = sent.code
                } else {
                    message = "Revisa el número e intenta de nuevo."
                }
            }
        } catch { message = "Revisa tu conexión e intenta de nuevo." }
    }
}

struct RegistryStep: View {
    @Environment(\.certificateAppearance) private var appearance
    let session: CertificateSession
    let suffix: String
    let done: () -> Void
    @State private var fingerprint = ""
    @State private var ruc = false
    @State private var busy = false
    @State private var message = ""

    var body: some View {
        StepScreen(title: appearance.registryStepTitle,
                   text: "Cédula terminada en \(suffix). Escribe el código dactilar que está al reverso de tu cédula.",
                   actionTitle: appearance.continueTitle, enabled: fingerprint.count >= 6, busy: busy, message: message,
                   action: { Task { await submit() } }) {
            TextField("Código dactilar", text: $fingerprint).textInputAutocapitalization(.characters)
                .autocorrectionDisabled().modifier(Field())
            Toggle(isOn: $ruc) {
                Text("Incluir mi RUC en el certificado")
                    .certificateText(.subheadline)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @MainActor private func submit() async {
        busy = true
        defer { busy = false }
        message = ""
        do {
            let code = fingerprint.uppercased().filter { !$0.isWhitespace }
            let (status, _) = try await session.transport.postJSON("identity", ["fingerprint": code, "has_ruc": ruc])
            if status == 200 { done() } else { message = "El Registro Civil no confirmó el código dactilar. Revísalo." }
        } catch { message = "Revisa tu conexión e intenta de nuevo." }
    }
}

struct NameStep: View {
    @Environment(\.certificateAppearance) private var appearance
    let session: CertificateSession
    let options: [CeremonyView.Status.NameOption]
    let done: () -> Void
    @State private var selected: String?
    @State private var busy = false
    @State private var message = ""

    var body: some View {
        StepScreen(title: "Confirma tu nombre", text: "Así aparecerá tu nombre en el certificado.",
                   actionTitle: "Confirmar", enabled: selected != nil, busy: busy, message: message,
                   action: { Task { await submit() } }) {
            ForEach(options) { option in
                let isSelected = selected == option.id
                Button { selected = option.id } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Nombres: \(option.first_name ?? "")").certificateText(.headline)
                            Text("Apellidos: \([option.last_name, option.second_last_name].compactMap { $0 }.joined(separator: " "))")
                                .certificateText(.subheadline, color: appearance.colors.textSecondary)
                        }
                        Spacer()
                        Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(isSelected ? appearance.colors.accent : appearance.colors.border)
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain).certificateCard(highlighted: isSelected)
            }
        }
        .onAppear { if options.count == 1 { selected = options.first?.id } }
    }

    @MainActor private func submit() async {
        guard let selected else { return }
        busy = true
        defer { busy = false }
        do {
            let (status, _) = try await session.transport.postJSON("identity", ["confirm_name": selected])
            if status == 200 { done() } else { message = "No se pudo confirmar. Intenta de nuevo." }
        } catch { message = "Revisa tu conexión e intenta de nuevo." }
    }
}

#endif
