import SwiftUI
#if canImport(DatilCertificates)
@_spi(Sample) import DatilCertificates
#endif

/// The SDK's consent and Files screens with sample documents and no network,
/// for the UI tests.
struct OfflineDemo: View {
    enum Step { case consent, save, done }
    @State private var step = Step.consent
    @State private var session = CertificateSession(offlineProtocol: SampleProtocol.self)

    private var appearance: CertificateAppearance {
        var style = CertificateAppearance()
        style.title = "Firma electrónica"
        style.introduction = "Revisa los dos documentos de ejemplo."
        style.saveTitle = "Guarda el archivo de prueba"
        style.saveInstructions = "Exporta la muestra a Archivos y selecciona la copia guardada para comprobarla."
        return style
    }

    var body: some View {
        switch step {
        case .consent:
            CertificateConsentView(session: session, appearance: appearance) { step = .save }
        case .save:
            if let file = Bundle.main.url(forResource: "Muestra", withExtension: "txt"),
               let bytes = try? Data(contentsOf: file),
               let certificate = Data(base64Encoded: bytes, options: .ignoreUnknownCharacters) {
                CertificateSaveView(session: session, serial: "01", encryptedPKCS12: certificate,
                                    filename: "Datil-MUESTRA", appearance: appearance) { step = .done }
            } else {
                Text("Falta el archivo de muestra.")
            }
        case .done:
            VStack(spacing: 12) {
                Text("Copia comprobada").font(.title.bold())
                Text("El archivo seleccionado coincide con la muestra.")
            }
        }
    }
}
