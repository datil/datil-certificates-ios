#if os(iOS)
import SwiftUI

/// Issuance in a test sale. The key and a one-day, self-signed test certificate
/// are made on the device; Datil's CA issues nothing. The customer saves and
/// checks the copy as in production.
struct TestIssuance: View {
    let session: CertificateSession
    let appearance: CertificateAppearance
    let finished: () -> Void
    @State private var password = ""
    @State private var confirmation = ""
    @State private var archive: Data?
    @State private var busy = false
    @State private var message = ""

    var body: some View {
        if let archive {
            CertificateSaveView(session: session, serial: "sandbox", encryptedPKCS12: archive,
                                filename: "Datil-PRUEBA", appearance: appearance, onConfirmed: finished)
        } else {
            StepScreen(title: "Crea tu certificado de prueba",
                       text: "Ambiente de pruebas. El certificado se crea en este teléfono, vale un día y no sirve para firmar documentos.",
                       actionTitle: "Crear certificado", enabled: password.count >= 8 && password == confirmation,
                       busy: busy, message: message, action: { Task { await create() } }) {
                CertificatePasswordFields(password: $password, confirmation: $confirmation)
            }
        }
    }

    @MainActor private func create() async {
        guard let order = session.transport.order else {
            message = "No se pudo crear el certificado. Intenta de nuevo."
            return
        }
        busy = true
        defer { busy = false }
        let secret = password
        do {
            archive = try await Task.detached { try CertificateKey(order: order).sandboxArchive(password: secret) }.value
            password = ""
            confirmation = ""
        } catch {
            message = "No se pudo crear el certificado. Intenta de nuevo."
        }
    }
}
#endif
