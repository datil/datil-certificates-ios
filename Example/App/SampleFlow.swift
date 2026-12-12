#if canImport(DatilCertificates)
import DatilCertificates
#endif
import SwiftUI

/// A pretend partner app: its customer buys a certificate, or gets one as a
/// gift, from the app's home screen. The settings hold what a real app ships
/// with: the publishable key and the partner slug.
struct SampleHome: View {
    @AppStorage("sample.publishableKey") private var key = ""
    @AppStorage("sample.partnerSlug") private var partner = ""
    @AppStorage("sample.nationalID") private var nationalID = "0000000001"
    @AppStorage("sample.email") private var email = ""
    @State private var settings = false
    @State private var sale: Sale?
    @State private var result = ""

    struct Sale: Identifiable {
        let id = UUID()
        let gift: Bool
    }

    private var configured: Bool { !key.isEmpty && !partner.isEmpty && email.contains("@") }

    var body: some View {
        NavigationView {
            List {
                if !configured {
                    Section {
                        Button("Configura la app de pruebas") { settings = true }
                    } footer: {
                        Text("Registra esta app en tu portal de socio y escribe su clave de pruebas.")
                    }
                }
                Section {
                    Button { start(gift: false) } label: {
                        Offer(symbol: "signature", title: "Comprar firma electrónica",
                              detail: "Pagas con tu cuenta de esta app.")
                    }
                    Button { start(gift: true) } label: {
                        Offer(symbol: "gift", title: "Recibe tu firma de regalo", detail: "Sin costo para ti.")
                    }
                } header: {
                    Text("Firma electrónica")
                }
                .disabled(!configured)
                if !result.isEmpty {
                    Section("Última venta") { Text(result) }
                }
            }
            .navigationTitle("Hola, Ana")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { settings = true } label: { Image(systemName: "gearshape") }
                        .accessibilityLabel("Ajustes")
                }
            }
        }
        .navigationViewStyle(.stack)
        .sheet(isPresented: $settings) { SampleSettings() }
        .fullScreenCover(item: $sale) { sale in flow(sale) }
    }

    private func start(gift: Bool) {
        do {
            try DatilCertificates.configure(publishableKey: key.trimmingCharacters(in: .whitespaces),
                                            partnerSlug: partner.trimmingCharacters(in: .whitespaces))
            result = ""
            sale = Sale(gift: gift)
        } catch {
            result = "Revisa la clave y el portal en Ajustes."
        }
    }

    @ViewBuilder private func flow(_ sale: Sale) -> some View {
        let customer = CertificateCustomer(nationalID: nationalID, email: email, name: "Ana María Prueba Datil")
        if sale.gift {
            CertificateFlowView(gift: CertificateGift(customer: customer, reference: "regalo-" + sale.id.uuidString)) {
                finish($0)
            } onCancel: { self.sale = nil }
        } else {
            // A real app charges its customer here and returns its transaction id.
            CertificateFlowView(customer: customer) { _ in "pago-" + UUID().uuidString } onFinished: {
                finish($0)
            } onCancel: { self.sale = nil }
        }
    }

    private func finish(_ outcome: CertificateOutcome) {
        sale = nil
        result = outcome.saved ? "Certificado guardado. Referencia \(outcome.reference)."
                               : "Venta \(outcome.reference) sin copia guardada."
    }
}

private struct Offer: View {
    let symbol: String
    let title: String
    let detail: String

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol).font(.title2).frame(width: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline).foregroundColor(.primary)
                Text(detail).font(.subheadline).foregroundColor(.secondary)
            }
        }
        .padding(.vertical, 6)
    }
}
