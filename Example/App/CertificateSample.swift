import SwiftUI

@main
struct CertificateSample: App {
    var body: some Scene {
        WindowGroup {
            // The UI tests run the SDK's consent and Files screens offline.
            if ProcessInfo.processInfo.arguments.contains("-offline-demo") { OfflineDemo() } else { SampleHome() }
        }
    }
}
