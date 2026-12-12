#if os(iOS)
import AVFoundation
import AWSPluginsCore
import CoreLocation
import FaceLiveness
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// The short-lived AWS credentials Datil issues for one liveness session.
struct CameraCredentials: Decodable {
    let access_key_id, secret_access_key, session_token, expiration: String
}

/// A face liveness session Datil opened, with the short-lived credentials the
/// camera streams under.
struct LivenessCapture: Identifiable {
    struct Credentials: AWSTemporaryCredentials, AWSCredentialsProvider {
        let accessKeyId, secretAccessKey, sessionToken: String
        let expiration: Date
        func fetchAWSCredentials() async throws -> AWSCredentials { self }
    }

    let id = UUID()
    let session, region: String
    let credentials: Credentials
    let grant: String

    init(session: String, region: String, credentials: CameraCredentials, grant: String) throws {
        let parser = ISO8601DateFormatter()
        parser.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        guard let expiration = parser.date(from: credentials.expiration) ?? ISO8601DateFormatter().date(from: credentials.expiration),
              expiration > Date() else { throw URLError(.userAuthenticationRequired) }
        self.session = session
        self.region = region
        self.grant = grant
        self.credentials = Credentials(accessKeyId: credentials.access_key_id, secretAccessKey: credentials.secret_access_key,
                                       sessionToken: credentials.session_token, expiration: expiration)
    }
}

struct LivenessCamera: View {
    let capture: LivenessCapture
    let finished: (Bool) -> Void
    @State private var presented = true

    var body: some View {
        VStack {
            FaceLivenessDetectorView(sessionID: capture.session, credentialsProvider: capture.credentials,
                                     region: capture.region, isPresented: $presented) { result in
                Task { @MainActor in
                    switch result {
                    case .success: finished(true)
                    case .failure: finished(false)
                    }
                }
            }
            Text(verbatim: "Con la tecnología de Datil").font(.footnote)
        }
    }
}

struct LivenessStep: View {
    @Environment(\.certificateAppearance) private var appearance
    let session: CertificateSession
    let locate: Bool
    let done: () -> Void
    @State private var capture: LivenessCapture?
    @State private var busy = false
    @State private var message = ""

    private struct Opened: Decodable {
        let grant, session, region: String
        let credentials: CameraCredentials
    }

    var body: some View {
        StepScreen(title: appearance.livenessStepTitle,
                   text: "Ubica tu rostro dentro del óvalo, con buena luz y sin lentes oscuros. Datil compara tu rostro con la foto del Registro Civil.",
                   actionTitle: "Abrir la cámara", enabled: true, busy: busy, message: message,
                   action: { Task { await open() } }) { EmptyView() }
            .fullScreenCover(item: $capture) { capture in
                LivenessCamera(capture: capture) { success in
                    self.capture = nil
                    Task { await finish(capture, success: success) }
                }
            }
    }

    @MainActor private func open() async {
        busy = true
        defer { busy = false }
        message = ""
        guard await AVCaptureDevice.requestAccess(for: .video) else {
            message = "Permite el uso de la cámara en Configuración."
            return
        }
        var body: [String: Any] = [:]
        if locate, let location = await LocationOnce().current() {
            body = ["latitude": location.coordinate.latitude, "longitude": location.coordinate.longitude]
        }
        do {
            let (status, data) = try await session.transport.postJSON("camera", body)
            if status == 429 {
                message = "Espera un minuto antes de volver a abrir la cámara."
                return
            }
            guard status == 200 else { throw URLError(.badServerResponse) }
            let opened = try JSONDecoder().decode(Opened.self, from: data)
            capture = try LivenessCapture(session: opened.session, region: opened.region,
                                          credentials: opened.credentials, grant: opened.grant)
        } catch { message = "No se pudo abrir la cámara. Intenta de nuevo." }
    }

    @MainActor private func finish(_ capture: LivenessCapture, success: Bool) async {
        busy = true
        defer { busy = false }
        do {
            var body: [String: Any] = ["grant": capture.grant]
            if !success { body["camera_closed"] = true }
            let (status, _) = try await session.transport.postJSON("verify-face", body)
            if success && status == 200 { done() } else if success {
                message = "No pudimos confirmar que eres tú. Intenta de nuevo con buena luz."
            } else {
                message = "La captura no se completó. Intenta de nuevo."
            }
        } catch { message = "Revisa tu conexión e intenta de nuevo." }
    }
}

/// One location fix for the camera's evidence, only when the partner asks for
/// it and the customer allows it.
final class LocationOnce: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var continuation: CheckedContinuation<CLLocation?, Never>?

    @MainActor func current() async -> CLLocation? {
        guard Bundle.main.object(forInfoDictionaryKey: "NSLocationWhenInUseUsageDescription") != nil else { return nil }
        return await withCheckedContinuation { continuation in
            self.continuation = continuation
            manager.delegate = self
            manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
            switch manager.authorizationStatus {
            case .notDetermined: manager.requestWhenInUseAuthorization()
            case .authorizedWhenInUse, .authorizedAlways: manager.requestLocation()
            default: resolve(nil)
            }
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways: manager.requestLocation()
        case .notDetermined: break
        default: resolve(nil)
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        resolve(locations.last)
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) { resolve(nil) }

    private func resolve(_ location: CLLocation?) {
        continuation?.resume(returning: location)
        continuation = nil
    }
}

struct DeclarationStep: View {
    @Environment(\.certificateAppearance) private var appearance
    let session: CertificateSession
    let done: () -> Void
    @State private var prompt: String?
    @State private var nonce: String?
    @State private var recording = false
    @State private var busy = false
    @State private var message = ""

    private struct Started: Decodable { let prompt, nonce: String }

    var body: some View {
        StepScreen(title: appearance.declarationStepTitle,
                   text: prompt.map { "Mira a la cámara y di en voz alta: «\($0)»" }
                       ?? "Graba un video corto diciendo en voz alta la frase que te mostraremos.",
                   actionTitle: prompt == nil ? "Ver la frase" : "Grabar", enabled: true, busy: busy, message: message,
                   action: { Task { await next() } }) { EmptyView() }
            .fullScreenCover(isPresented: $recording) {
                VideoRecorder { url in
                    recording = false
                    if let url { Task { await submit(url) } }
                }.ignoresSafeArea()
            }
    }

    @MainActor private func next() async {
        message = ""
        if prompt != nil {
            guard await AVCaptureDevice.requestAccess(for: .video), await AVCaptureDevice.requestAccess(for: .audio) else {
                message = "Permite el uso de la cámara y el micrófono en Configuración."
                return
            }
            recording = true
            return
        }
        busy = true
        defer { busy = false }
        do {
            let (status, data) = try await session.transport.postJSON("declaration", ["start": true])
            guard status == 200 else { throw URLError(.badServerResponse) }
            let started = try JSONDecoder().decode(Started.self, from: data)
            prompt = started.prompt
            nonce = started.nonce
        } catch { message = "No se pudo preparar la declaración. Intenta de nuevo." }
    }

    @MainActor private func submit(_ url: URL) async {
        guard let nonce else { return }
        busy = true
        defer {
            busy = false
            try? FileManager.default.removeItem(at: url)
        }
        do {
            let clip = try await DeclarationClip.prepare(url)
            let (status, _) = try await session.transport.postJSON("declaration", [
                "nonce": nonce, "video": clip.video, "frames": clip.frames
            ])
            if status == 200 { done() } else { message = "No se pudo guardar la grabación. Graba de nuevo." }
        } catch {
            message = "La grabación debe durar entre 1 y 20 segundos. Graba de nuevo."
        }
    }
}

/// The recording as Datil keeps it: an MP4 up to 4.5 MB and up to eight
/// 360-pixel JPEG frames, base64.
enum DeclarationClip {
    static func prepare(_ url: URL) async throws -> (video: String, frames: [String]) {
        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration).seconds
        guard duration.isFinite, duration >= 1, duration <= 21,
              let converter = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetMediumQuality)
        else { throw URLError(.cannotDecodeContentData) }
        let output = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mp4")
        defer { try? FileManager.default.removeItem(at: output) }
        converter.outputURL = output
        converter.outputFileType = .mp4
        await converter.export()
        guard converter.status == .completed,
              let size = try output.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= 4_500_000
        else { throw URLError(.dataLengthExceedsMaximum) }
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 360, height: 360)
        var frames: [String] = []
        for second in stride(from: min(1, duration / 2), to: duration, by: 2.5).prefix(8) {
            let image = try generator.copyCGImage(at: CMTime(seconds: second, preferredTimescale: 600), actualTime: nil)
            guard let jpeg = UIImage(cgImage: image).jpegData(compressionQuality: 0.65) else {
                throw URLError(.cannotDecodeContentData)
            }
            frames.append(jpeg.base64EncodedString())
        }
        return (try Data(contentsOf: output).base64EncodedString(), frames)
    }
}

/// The system camera, front-facing, recording up to twenty seconds of video.
struct VideoRecorder: UIViewControllerRepresentable {
    let finished: (URL?) -> Void

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.mediaTypes = [UTType.movie.identifier]
        picker.cameraCaptureMode = .video
        if UIImagePickerController.isCameraDeviceAvailable(.front) { picker.cameraDevice = .front }
        picker.videoMaximumDuration = 20
        picker.videoQuality = .typeMedium
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(finished) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let finished: (URL?) -> Void
        init(_ finished: @escaping (URL?) -> Void) { self.finished = finished }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            finished(info[.mediaURL] as? URL)
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { finished(nil) }
    }
}
#endif
