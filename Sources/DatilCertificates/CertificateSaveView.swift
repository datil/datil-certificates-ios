#if os(iOS)
import SwiftUI
import UniformTypeIdentifiers

private struct CertificateFile: FileDocument {
    static var readableContentTypes: [UTType] { [.pkcs12] }
    let bytes: Data
    init(_ bytes: Data) { self.bytes = bytes }
    init(configuration: ReadConfiguration) throws {
        guard let bytes = configuration.file.regularFileContents else { throw CocoaError(.fileReadUnknown) }
        self.bytes = bytes
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: bytes)
    }
}

/// Exports an encrypted PKCS#12 and confirms the holder can read back that exact file.
public struct CertificateSaveView: View {
    private let bytes: Data
    private let session: CertificateSession
    private let serial: String
    private let filename: String
    private let appearance: CertificateAppearance
    private let onConfirmed: () -> Void
    @State private var exporting = false
    @State private var selecting = false
    @State private var exported = false
    @State private var failed = false

    @State private var statements: [SaleTransport.Statement] = []
    @State private var accepted = Set<String>()
    @State private var sending = false

    public init(session: CertificateSession, serial: String, encryptedPKCS12: Data, filename: String, appearance: CertificateAppearance = .init(),
                onConfirmed: @escaping () -> Void) {
        self.session = session
        self.serial = serial
        self.bytes = encryptedPKCS12
        self.filename = filename
        self.appearance = appearance
        self.onConfirmed = onConfirmed
    }

    public var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: appearance.layout.sectionSpacing) {
                    Image(systemName: exported ? "folder.badge.checkmark" : "square.and.arrow.down")
                        .font(.largeTitle).foregroundStyle(appearance.colors.accent)
                    Text(exported ? appearance.confirmFileButton : appearance.saveTitle)
                        .certificateText(.largeTitle)
                        .accessibilityAddTraits(.isHeader)
                    Text(appearance.saveInstructions)
                        .certificateText(.body, color: appearance.colors.textSecondary)
                    VStack(alignment: .leading, spacing: 14) {
                        ForEach(statements) { statement in
                            Toggle(isOn: Binding(
                                get: { accepted.contains(statement.key) },
                                set: { enabled in
                                    if enabled { accepted.insert(statement.key) } else { accepted.remove(statement.key) }
                                }
                            )) {
                                Text(statement.text)
                                    .certificateText(.subheadline)
                                    .multilineTextAlignment(.leading)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .certificateCard()
                    if !appearance.layout.pinPrimaryActionToBottom {
                        saveActions
                    }
                    if sending { ProgressView() }
                    if failed && statements.isEmpty {
                        Button(appearance.retryTitle) { Task { await loadTerms() } }
                            .buttonStyle(CertificateSecondaryButtonStyle())
                    }
                    if failed {
                        Text("No se pudo comprobar el archivo. Selecciona la copia que guardaste.")
                            .certificateText(.footnote, color: appearance.colors.error)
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
                    saveActions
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
        .task { await loadTerms() }
        .fileExporter(isPresented: $exporting, document: CertificateFile(bytes),
                      contentType: .pkcs12, defaultFilename: filename) { result in
            if case .success = result { exported = true; failed = false }
            else if case .failure(let failure) = result { failed = !Self.cancelled(failure) }
        }
        .fileImporter(isPresented: $selecting, allowedContentTypes: [.pkcs12, .data]) { result in
            do {
                let url = try result.get()
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                let handle = try FileHandle(forReadingFrom: url)
                defer { try? handle.close() }
                guard !bytes.isEmpty, try handle.seekToEnd() == UInt64(bytes.count) else {
                    throw CocoaError(.fileReadCorruptFile)
                }
                try handle.seek(toOffset: 0)
                guard try handle.read(upToCount: bytes.count + 1) == bytes else {
                    throw CocoaError(.fileReadCorruptFile)
                }
                failed = false
                sending = true
                Task { @MainActor in
                    defer { sending = false }
                    do {
                        try await session.transport.confirmDelivery(serial: serial, statements: statements)
                        onConfirmed()
                    } catch { failed = true }
                }
            } catch let failure { failed = !Self.cancelled(failure) }
        }
    }

    @ViewBuilder
    private var saveActions: some View {
        Button {
            if exported { selecting = true } else { exporting = true }
        } label: {
            Text(exported ? appearance.confirmFileButton : appearance.saveButton)
        }
        .buttonStyle(CertificatePrimaryButtonStyle())
        .disabled(!allAccepted || sending)
        if exported {
            Button(appearance.saveButton) { exporting = true }
                .buttonStyle(CertificateSecondaryButtonStyle())
                .disabled(!allAccepted || sending)
        }
    }

    private var allAccepted: Bool {
        !statements.isEmpty && accepted == Set(statements.map(\.key))
    }

    @MainActor private func loadTerms() async {
        do { statements = try await session.transport.statements(); failed = false }
        catch { failed = true }
    }

    private static func cancelled(_ error: Error) -> Bool {
        (error as NSError).domain == NSCocoaErrorDomain && (error as NSError).code == NSUserCancelledError
    }
}
#endif
