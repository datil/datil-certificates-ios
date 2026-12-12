#if os(iOS)
import Darwin
import Foundation

enum CertificateDevice {
    static var userAgent: String {
        var hardware = utsname()
        uname(&hardware)
        let model = withUnsafeBytes(of: &hardware.machine) {
            String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self)
        }
        let app = Bundle.main.bundleIdentifier ?? "unknown"
        let appVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "unknown"
        let os = ProcessInfo.processInfo.operatingSystemVersion
        return "DatilCertificates/\(DatilCertificates.version) (iOS \(os.majorVersion).\(os.minorVersion).\(os.patchVersion); \(model)) \(app)/\(appVersion)"
    }
}
#endif
