import SwiftUI

/// What a real app ships with, and the test customer a test sale uses.
struct SampleSettings: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("sample.publishableKey") private var key = ""
    @AppStorage("sample.partnerSlug") private var partner = ""
    @AppStorage("sample.nationalID") private var nationalID = "0000000001"
    @AppStorage("sample.email") private var email = ""

    private let scenarios = [
        ("0000000001", "Pasa todos los pasos"),
        ("0000000002", "El Registro Civil rechaza el código dactilar"),
        ("0000000003", "La primera comparación facial no coincide"),
        ("0000000004", "Pide la declaración en voz alta"),
        ("0000000005", "Revisión aprobada al minuto"),
        ("0000000006", "Revisión rechazada al minuto")
    ]

    var body: some View {
        NavigationView {
            Form {
                Section {
                    CopyRow(label: "Bundle ID", value: Bundle.main.bundleIdentifier)
                    CopyRow(label: "Team ID", value: SigningTeam.current)
                } header: {
                    Text("Registra esta app en tu portal")
                } footer: {
                    Text("En tu portal de socio, abre Aplicaciones y registra una app de Pruebas con estos datos. Para probar regalos, permite obsequios en esa app.")
                }
                Section("Clave de la app registrada") {
                    TextField("Clave publicable (dtl_pk_test_…)", text: $key)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    TextField("Portal del socio (slug)", text: $partner)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                }
                Section {
                    Picker("Cédula", selection: $nationalID) {
                        ForEach(scenarios, id: \.0) { cedula, outcome in
                            VStack(alignment: .leading) {
                                Text(cedula).font(.body.monospaced())
                                Text(outcome).font(.caption).foregroundColor(.secondary)
                            }.tag(cedula)
                        }
                    }
                    TextField("Correo", text: $email).keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                } header: {
                    Text("Cliente de prueba")
                } footer: {
                    Text("Cada cédula de prueba lleva a un resultado fijo. El código del celular es 000000.")
                }
            }
            .navigationTitle("Ajustes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Listo") { dismiss() } }
            }
        }
    }
}

private struct CopyRow: View {
    let label: String
    let value: String?
    @State private var copied = false

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(label).font(.caption).foregroundColor(.secondary)
                Text(value ?? "Solo en un iPhone").font(.body.monospaced())
            }
            Spacer()
            if let value {
                Button(copied ? "Copiado" : "Copiar") {
                    UIPasteboard.general.string = value
                    copied = true
                }
                .buttonStyle(.borderless)
            }
        }
    }
}

/// The Apple team that signed this build, read from its provisioning profile.
/// A simulator build carries no profile, and the portal needs the team of the
/// build that runs on the phone.
private enum SigningTeam {
    static let current: String? = {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url),
              let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex),
              let plist = try? PropertyListSerialization.propertyList(
                  from: data.subdata(in: start.lowerBound..<end.upperBound), format: nil) as? [String: Any],
              let teams = plist["TeamIdentifier"] as? [String]
        else { return nil }
        return teams.first
    }()
}
