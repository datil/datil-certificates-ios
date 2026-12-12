import Foundation
#if os(iOS)
import SwiftUI
import UIKit
#endif

/// Platform-independent RGBA color representation used by JSON design-token decoding.
public struct CertificateRGBA: Equatable, Hashable, Codable {
    public var red: Double
    public var green: Double
    public var blue: Double
    public var opacity: Double

    public init(red: Double, green: Double, blue: Double, opacity: Double = 1.0) {
        self.red = red
        self.green = green
        self.blue = blue
        self.opacity = opacity
    }

    /// Parses `#RRGGBB` or `#RRGGBBAA` hex strings (with or without leading `#`).
    public init?(hex: String) {
        let cleaned = hex.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "#", with: "")
        guard cleaned.count == 6 || cleaned.count == 8, let value = UInt64(cleaned, radix: 16) else {
            return nil
        }
        if cleaned.count == 6 {
            red = Double((value >> 16) & 0xFF) / 255.0
            green = Double((value >> 8) & 0xFF) / 255.0
            blue = Double(value & 0xFF) / 255.0
            opacity = 1.0
        } else {
            red = Double((value >> 24) & 0xFF) / 255.0
            green = Double((value >> 16) & 0xFF) / 255.0
            blue = Double((value >> 8) & 0xFF) / 255.0
            opacity = Double(value & 0xFF) / 255.0
        }
    }
}

/// Adaptive light/dark RGBA token pair.
public struct CertificateAdaptiveColor: Equatable, Hashable {
    public var light: CertificateRGBA
    public var dark: CertificateRGBA

    public init(light: CertificateRGBA, dark: CertificateRGBA? = nil) {
        self.light = light
        self.dark = dark ?? light
    }
}

/// Platform-independent typography specification for a single text role.
public struct CertificateFontSpec: Equatable, Hashable {
    public enum Weight: String, Equatable, Hashable, Codable {
        case ultraLight, thin, light, regular, medium, semibold, bold, heavy, black
    }

    public var family: String?
    public var postScriptName: String?
    public var size: Double
    public var weight: Weight
    public var tracking: Double
    public var lineHeightMultiplier: Double?
    public var uppercase: Bool

    public init(
        family: String? = nil,
        postScriptName: String? = nil,
        size: Double,
        weight: Weight = .regular,
        tracking: Double = 0,
        lineHeightMultiplier: Double? = nil,
        uppercase: Bool = false
    ) {
        self.family = family
        self.postScriptName = postScriptName
        self.size = size
        self.weight = weight
        self.tracking = tracking
        self.lineHeightMultiplier = lineHeightMultiplier
        self.uppercase = uppercase
    }

    /// Resolves the PostScript font name for custom font families (e.g. `"Manrope"` + `.semibold` -> `"Manrope-SemiBold"`).
    public var resolvedFontName: String? {
        if let postScriptName, !postScriptName.isEmpty { return postScriptName }
        guard let family, !family.isEmpty else { return nil }
        if family.contains("-") { return family }
        let suffix: String
        switch weight {
        case .ultraLight: suffix = "ExtraLight"
        case .thin: suffix = "Thin"
        case .light: suffix = "Light"
        case .regular: suffix = "Regular"
        case .medium: suffix = "Medium"
        case .semibold: suffix = "SemiBold"
        case .bold: suffix = "Bold"
        case .heavy, .black: suffix = "ExtraBold"
        }
        return "\(family.replacingOccurrences(of: " ", with: ""))-\(suffix)"
    }
}

/// Decoded design-token theme payload. Supports both Datil's flat JSON schema
/// and SwiftUI-native design system snapshots (`nativeSwiftUI.colors` + `nativeSwiftUI.typography`).
public struct CertificateDesignTokens: Equatable {
    public enum DecodeError: Error, Equatable {
        case invalidFormat
    }

    public var colors: [String: CertificateAdaptiveColor]
    public var typography: [String: CertificateFontSpec]
    public var layout: LayoutTokens?

    public struct LayoutTokens: Equatable, Codable {
        public var cardCornerRadius: Double?
        public var inputCornerRadius: Double?
        public var buttonCornerRadius: Double?
        public var buttonHeight: Double?
        public var inputBorderWidth: Double?
        public var cardBorderWidth: Double?
        public var horizontalPadding: Double?
        public var sectionSpacing: Double?
        public var pinPrimaryActionToBottom: Bool?
    }

    public init(
        colors: [String: CertificateAdaptiveColor] = [:],
        typography: [String: CertificateFontSpec] = [:],
        layout: LayoutTokens? = nil
    ) {
        self.colors = colors
        self.typography = typography
        self.layout = layout
    }

    public static func decode(from data: Data) throws -> CertificateDesignTokens {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw DecodeError.invalidFormat
        }
        if let native = root["nativeSwiftUI"] as? [String: Any] {
            return decodeNativeSwiftUI(native)
        }
        if root["colors"] != nil || root["typography"] != nil || root["layout"] != nil {
            return decodeFlat(root)
        }
        throw DecodeError.invalidFormat
    }

    private static func decodeNativeSwiftUI(_ native: [String: Any]) -> CertificateDesignTokens {
        var parsedColors: [String: CertificateAdaptiveColor] = [:]
        if let rawColors = native["colors"] as? [String: Any] {
            for (key, value) in rawColors {
                guard let dict = value as? [String: Any],
                      let modes = dict["modes"] as? [String: Any] else { continue }
                let light = parseRGBA(modes["light"])
                let dark = parseRGBA(modes["dark"])
                if let light {
                    parsedColors[key] = CertificateAdaptiveColor(light: light, dark: dark ?? light)
                } else if let dark {
                    parsedColors[key] = CertificateAdaptiveColor(light: dark, dark: dark)
                }
            }
        }

        var parsedTypography: [String: CertificateFontSpec] = [:]
        if let rawTypo = native["typography"] as? [String: Any] {
            for (key, value) in rawTypo {
                guard let dict = value as? [String: Any],
                      let size = (dict["fontSizePoints"] as? NSNumber)?.doubleValue else { continue }
                let family = dict["fontFamily"] as? String
                let psName = dict["fontPostScriptName"] as? String
                let weightRaw = (dict["fontWeight"] as? String ?? "regular").lowercased()
                let weight = CertificateFontSpec.Weight(rawValue: weightRaw) ?? .regular
                let tracking = (dict["trackingPoints"] as? NSNumber)?.doubleValue ?? 0
                let lineHeight = (dict["lineHeightMultiplier"] as? NSNumber)?.doubleValue
                let uppercase = (dict["uppercase"] as? Bool) ?? false
                parsedTypography[key] = CertificateFontSpec(
                    family: family,
                    postScriptName: psName,
                    size: size,
                    weight: weight,
                    tracking: tracking,
                    lineHeightMultiplier: lineHeight,
                    uppercase: uppercase
                )
            }
        }
        return CertificateDesignTokens(colors: parsedColors, typography: parsedTypography, layout: nil)
    }

    private static func decodeFlat(_ root: [String: Any]) -> CertificateDesignTokens {
        var parsedColors: [String: CertificateAdaptiveColor] = [:]
        if let rawColors = root["colors"] as? [String: Any] {
            for (key, value) in rawColors {
                if let hex = value as? String, let rgba = CertificateRGBA(hex: hex) {
                    parsedColors[key] = CertificateAdaptiveColor(light: rgba, dark: rgba)
                } else if let dict = value as? [String: Any] {
                    let light = parseRGBA(dict["light"]) ?? parseRGBA(dict)
                    let dark = parseRGBA(dict["dark"])
                    if let light {
                        parsedColors[key] = CertificateAdaptiveColor(light: light, dark: dark ?? light)
                    }
                }
            }
        }

        var parsedTypography: [String: CertificateFontSpec] = [:]
        if let rawTypo = root["typography"] as? [String: Any] {
            for (key, value) in rawTypo {
                guard let dict = value as? [String: Any],
                      let size = (dict["size"] as? NSNumber)?.doubleValue
                          ?? (dict["fontSizePoints"] as? NSNumber)?.doubleValue else { continue }
                let family = (dict["family"] as? String) ?? (dict["fontFamily"] as? String)
                let psName = (dict["postScriptName"] as? String) ?? (dict["fontPostScriptName"] as? String)
                let weightRaw = ((dict["weight"] as? String) ?? (dict["fontWeight"] as? String) ?? "regular").lowercased()
                let weight = CertificateFontSpec.Weight(rawValue: weightRaw) ?? .regular
                let tracking = (dict["tracking"] as? NSNumber)?.doubleValue
                    ?? (dict["trackingPoints"] as? NSNumber)?.doubleValue ?? 0
                let lineHeight = (dict["lineHeightMultiplier"] as? NSNumber)?.doubleValue
                let uppercase = (dict["uppercase"] as? Bool) ?? false
                parsedTypography[key] = CertificateFontSpec(
                    family: family,
                    postScriptName: psName,
                    size: size,
                    weight: weight,
                    tracking: tracking,
                    lineHeightMultiplier: lineHeight,
                    uppercase: uppercase
                )
            }
        }

        var layoutTokens: LayoutTokens?
        if let rawLayout = root["layout"],
           let layoutData = try? JSONSerialization.data(withJSONObject: rawLayout) {
            layoutTokens = try? JSONDecoder().decode(LayoutTokens.self, from: layoutData)
        }
        return CertificateDesignTokens(colors: parsedColors, typography: parsedTypography, layout: layoutTokens)
    }

    private static func parseRGBA(_ raw: Any?) -> CertificateRGBA? {
        if let hex = raw as? String { return CertificateRGBA(hex: hex) }
        guard let dict = raw as? [String: Any],
              let r = (dict["red"] as? NSNumber)?.doubleValue,
              let g = (dict["green"] as? NSNumber)?.doubleValue,
              let b = (dict["blue"] as? NSNumber)?.doubleValue else { return nil }
        let a = (dict["opacity"] as? NSNumber)?.doubleValue ?? (dict["alpha"] as? NSNumber)?.doubleValue ?? 1.0
        return CertificateRGBA(red: r, green: g, blue: b, opacity: a)
    }
}

#if os(iOS)
extension Color {
    /// Creates an adaptive SwiftUI color from light and dark RGBA tokens.
    public static func certificateAdaptive(light: CertificateRGBA, dark: CertificateRGBA) -> Color {
        Color(UIColor { traits in
            let c = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: c.red, green: c.green, blue: c.blue, alpha: c.opacity)
        })
    }

    /// Creates an adaptive SwiftUI color from light and dark `#RRGGBB` / `#RRGGBBAA` hex strings.
    public static func certificateHex(_ lightHex: String, dark darkHex: String? = nil) -> Color {
        let light = CertificateRGBA(hex: lightHex) ?? CertificateRGBA(red: 0, green: 0, blue: 0)
        let dark = darkHex.flatMap(CertificateRGBA.init(hex:)) ?? light
        return certificateAdaptive(light: light, dark: dark)
    }

    static func from(_ token: CertificateAdaptiveColor) -> Color {
        certificateAdaptive(light: token.light, dark: token.dark)
    }
}

extension CertificateFontSpec {
    public var swiftUIWeight: Font.Weight {
        switch weight {
        case .ultraLight: return .ultraLight
        case .thin: return .thin
        case .light: return .light
        case .regular: return .regular
        case .medium: return .medium
        case .semibold: return .semibold
        case .bold: return .bold
        case .heavy: return .heavy
        case .black: return .black
        }
    }

    public func font(relativeTo textStyle: Font.TextStyle) -> Font {
        if let name = resolvedFontName {
            return .custom(name, size: CGFloat(size), relativeTo: textStyle)
        }
        return .system(size: CGFloat(size), weight: swiftUIWeight)
    }

    public var lineSpacing: CGFloat {
        guard let multiplier = lineHeightMultiplier, multiplier > 1.0 else { return 0 }
        return CGFloat(size * max(0, multiplier - 1.15))
    }
}

/// Full visual theme, typography, layout, and copy configuration for `DatilCertificates`.
///
/// Every visual attribute — colors (light & dark adaptive), custom fonts, spacing,
/// corner radii, button geometry, and screen copy — can be configured either directly
/// in Swift or by loading a design-system JSON snapshot via `fromDesignTokens(data:)`.
/// Legal agreements and the Datil attribution footer remain controlled by Datil.
public struct CertificateAppearance {
    /// Semantic color tokens for every surface, text role, button, input, and feedback state.
    public struct Colors {
        public var background: Color = Color(uiColor: .systemBackground)
        public var secondaryBackground: Color = Color(uiColor: .secondarySystemBackground)
        public var inputBackground: Color = Color(uiColor: .secondarySystemBackground)
        public var inputDisabledBackground: Color = Color(uiColor: .tertiarySystemFill)

        public var textPrimary: Color = .primary
        public var textSecondary: Color = .secondary
        public var textTertiary: Color = Color(uiColor: .tertiaryLabel)
        public var textPlaceholder: Color = Color(uiColor: .placeholderText)
        public var textDisabled: Color = Color(uiColor: .tertiaryLabel)

        public var accent: Color = .accentColor
        public var link: Color = .accentColor

        public var primaryButtonBackground: Color = .accentColor
        public var primaryButtonForeground: Color = .white
        public var primaryButtonDisabledBackground: Color = Color(uiColor: .systemGray5)
        public var primaryButtonDisabledForeground: Color = Color(uiColor: .systemGray)

        public var secondaryButtonBackground: Color = .clear
        public var secondaryButtonForeground: Color = .accentColor
        public var secondaryButtonBorder: Color = .clear

        public var border: Color = Color(uiColor: .separator).opacity(0.45)
        public var borderFocused: Color = .accentColor
        public var borderError: Color = .red
        public var divider: Color = Color(uiColor: .separator)

        public var error: Color = .red
        public var success: Color = .green
        public var warning: Color = .orange
        public var info: Color = .blue

        public init() {}
    }

    /// Typography roles across every screen of the certificate ceremony.
    public struct Typography {
        public var largeTitle = CertificateFontSpec(size: 32, weight: .semibold, tracking: -0.3)
        public var title = CertificateFontSpec(size: 24, weight: .semibold, tracking: -0.2)
        public var headline = CertificateFontSpec(size: 17, weight: .semibold, tracking: -0.1)
        public var body = CertificateFontSpec(size: 17, weight: .regular)
        public var subheadline = CertificateFontSpec(size: 15, weight: .regular)
        public var button = CertificateFontSpec(size: 17, weight: .semibold)
        public var footnote = CertificateFontSpec(size: 13, weight: .regular)
        public var caption = CertificateFontSpec(size: 12, weight: .regular)

        public init() {}

        /// Applies a single custom font family (e.g. `"Manrope"` or `"Nunito Sans"`) to every role.
        public mutating func setFontFamily(_ family: String) {
            largeTitle.family = family
            title.family = family
            headline.family = family
            body.family = family
            subheadline.family = family
            button.family = family
            footnote.family = family
            caption.family = family
        }
    }

    /// Shape, spacing, and button placement parameters.
    public struct Layout {
        public var cardCornerRadius: CGFloat = 14
        public var inputCornerRadius: CGFloat = 12
        public var buttonCornerRadius: CGFloat = 12
        public var buttonHeight: CGFloat = 50
        public var inputBorderWidth: CGFloat = 1
        public var cardBorderWidth: CGFloat = 0
        public var horizontalPadding: CGFloat = 24
        public var sectionSpacing: CGFloat = 20
        public var maxContentWidth: CGFloat = 560
        public var pinPrimaryActionToBottom: Bool = false
        public var preferredColorScheme: ColorScheme? = nil

        public init() {}
    }

    public var colors = Colors()
    public var typography = Typography()
    public var layout = Layout()

    // Backwards-compatible convenience accessors.
    public var accent: Color {
        get { colors.accent }
        set {
            colors.accent = newValue
            colors.link = newValue
            colors.primaryButtonBackground = newValue
            colors.secondaryButtonForeground = newValue
            colors.borderFocused = newValue
        }
    }

    public var background: Color {
        get { colors.background }
        set { colors.background = newValue }
    }

    // Screen copy (backwards-compatible + extended per-step titles).
    public var title = "Tu certificado de firma electrónica"
    public var introduction = "Revisa los documentos para iniciar la verificación de tu identidad."
    public var continueTitle = "Continuar"
    public var saveTitle = "Guarda tu certificado"
    public var saveInstructions = "Guarda el archivo protegido por tu contraseña. Luego selecciona la copia guardada para confirmar la entrega."
    public var saveButton = "Guardar en Archivos"
    public var confirmFileButton = "Comprobar la copia guardada"
    public var retryTitle = "Reintentar"
    public var cancelTitle = "Cancelar"
    public var closeTitle = "Cerrar"
    public var doneTitle = "Terminar"
    public var phoneStepTitle = "Confirma tu celular"
    public var registryStepTitle = "Verifica tu identidad"
    public var livenessStepTitle = "Verifica que eres tú"
    public var declarationStepTitle = "Graba tu declaración"
    public var issuanceStepTitle = "Protege tu certificado"

    public init() {}

    /// Builds a `CertificateAppearance` from a JSON design-token file.
    ///
    /// Accepts both Datil's flat JSON schema (`colors`, `typography`, `layout`) and
    /// SwiftUI design-system snapshots (`nativeSwiftUI.colors`, `nativeSwiftUI.typography`).
    public static func fromDesignTokens(data: Data) throws -> CertificateAppearance {
        let tokens = try CertificateDesignTokens.decode(from: data)
        var appearance = CertificateAppearance()

        func color(_ keys: [String]) -> Color? {
            for key in keys {
                if let token = tokens.colors[key] { return .from(token) }
            }
            return nil
        }

        if let c = color(["background", "color-general/background/primary"]) { appearance.colors.background = c }
        if let c = color(["secondaryBackground", "color-general/background/secondary"]) { appearance.colors.secondaryBackground = c }
        if let c = color(["inputBackground", "color-libraries/component-core/input/text-input/surface-default", "color-general/background/secondary"]) {
            appearance.colors.inputBackground = c
        }
        if let c = color(["inputDisabledBackground", "color-libraries/component-core/input/text-input/surface-disabled"]) {
            appearance.colors.inputDisabledBackground = c
        }

        if let c = color(["textPrimary", "color-general/text/primary"]) { appearance.colors.textPrimary = c }
        if let c = color(["textSecondary", "color-general/text/secondary"]) { appearance.colors.textSecondary = c }
        if let c = color(["textTertiary", "color-general/text/tertiary"]) { appearance.colors.textTertiary = c }
        if let c = color(["textPlaceholder", "color-libraries/component-core/input/text-input/text-placeholder", "color-general/text/placeholder"]) {
            appearance.colors.textPlaceholder = c
        }
        if let c = color(["textDisabled", "color-general/text/disabled"]) { appearance.colors.textDisabled = c }

        if let c = color(["accent", "color-libraries/component-core/button/solid/primary/surface-default", "color-general/background/brand-internal-roma"]) {
            appearance.colors.accent = c
            appearance.colors.primaryButtonBackground = c
        }
        if let c = color(["link", "color-general/text/link"]) { appearance.colors.link = c }

        if let c = color(["primaryButtonBackground", "color-libraries/component-core/button/solid/primary/surface-default"]) {
            appearance.colors.primaryButtonBackground = c
        }
        if let c = color(["primaryButtonForeground", "color-libraries/component-core/button/solid/primary/text-label-text"]) {
            appearance.colors.primaryButtonForeground = c
        }
        if let c = color(["primaryButtonDisabledBackground", "color-libraries/component-core/button/solid/primary/surface-disabled"]) {
            appearance.colors.primaryButtonDisabledBackground = c
        }
        if let c = color(["primaryButtonDisabledForeground", "color-libraries/component-core/button/solid/primary/text-label-text-disabled"]) {
            appearance.colors.primaryButtonDisabledForeground = c
        }
        if let c = color(["secondaryButtonBackground", "color-libraries/component-core/button/solid/secondary/surface-default"]) {
            appearance.colors.secondaryButtonBackground = c
        }
        if let c = color(["secondaryButtonForeground", "color-libraries/component-core/button/solid/secondary/text-label-text"]) {
            appearance.colors.secondaryButtonForeground = c
        }
        if let c = color(["secondaryButtonBorder", "color-general/border/secondary"]) {
            appearance.colors.secondaryButtonBorder = c
        }

        if let c = color(["border", "color-libraries/component-core/input/text-input/border-input-text", "color-general/border/secondary"]) {
            appearance.colors.border = c
        }
        if let c = color(["borderFocused", "color-libraries/component-core/input/text-input/border-input-focus", "color-general/border/focus"]) {
            appearance.colors.borderFocused = c
        }
        if let c = color(["borderError", "color-libraries/component-core/input/text-input/border-input-text-error", "color-general/border/feedback-error"]) {
            appearance.colors.borderError = c
        }
        if let c = color(["divider", "color-general/border/tertiary"]) { appearance.colors.divider = c }

        if let c = color(["error", "color-general/text/feedback-error-primary"]) { appearance.colors.error = c }
        if let c = color(["success", "color-general/text/feedback-success-primary"]) { appearance.colors.success = c }
        if let c = color(["warning", "color-general/text/feedback-warning-primary"]) { appearance.colors.warning = c }
        if let c = color(["info", "color-general/text/feedback-information-primary"]) { appearance.colors.info = c }

        func font(_ keys: [String]) -> CertificateFontSpec? {
            for key in keys {
                if let spec = tokens.typography[key] { return spec }
            }
            return nil
        }

        if let f = font(["largeTitle", "iOS/Emphasis/Large Title"]) { appearance.typography.largeTitle = f }
        if let f = font(["title", "iOS/Emphasis/Title", "iOS/Emphasis/Title2"]) { appearance.typography.title = f }
        if let f = font(["headline", "iOS/Regular/Headline", "iOS/Emphasis/Body Emphasized"]) { appearance.typography.headline = f }
        if let f = font(["body", "iOS/Regular/Body"]) { appearance.typography.body = f }
        if let f = font(["subheadline", "iOS/Regular/Subheadline"]) { appearance.typography.subheadline = f }
        if let f = font(["button", "iOS/Emphasis/Body Emphasized", "iOS/Regular/Headline"]) { appearance.typography.button = f }
        if let f = font(["footnote", "iOS/Regular/Footnote"]) { appearance.typography.footnote = f }
        if let f = font(["caption", "iOS/Regular/Caption 1"]) { appearance.typography.caption = f }

        if let layout = tokens.layout {
            if let v = layout.cardCornerRadius { appearance.layout.cardCornerRadius = CGFloat(v) }
            if let v = layout.inputCornerRadius { appearance.layout.inputCornerRadius = CGFloat(v) }
            if let v = layout.buttonCornerRadius { appearance.layout.buttonCornerRadius = CGFloat(v) }
            if let v = layout.buttonHeight { appearance.layout.buttonHeight = CGFloat(v) }
            if let v = layout.inputBorderWidth { appearance.layout.inputBorderWidth = CGFloat(v) }
            if let v = layout.cardBorderWidth { appearance.layout.cardBorderWidth = CGFloat(v) }
            if let v = layout.horizontalPadding { appearance.layout.horizontalPadding = CGFloat(v) }
            if let v = layout.sectionSpacing { appearance.layout.sectionSpacing = CGFloat(v) }
            if let v = layout.pinPrimaryActionToBottom { appearance.layout.pinPrimaryActionToBottom = v }
        }

        return appearance
    }
}

// MARK: - SwiftUI Environment & Styling Primitives

private struct CertificateAppearanceKey: EnvironmentKey {
    static let defaultValue = CertificateAppearance()
}

extension EnvironmentValues {
    var certificateAppearance: CertificateAppearance {
        get { self[CertificateAppearanceKey.self] }
        set { self[CertificateAppearanceKey.self] = newValue }
    }
}

enum CertificateTextRole {
    case largeTitle, title, headline, body, subheadline, button, footnote, caption

    var textStyle: Font.TextStyle {
        switch self {
        case .largeTitle: return .largeTitle
        case .title: return .title2
        case .headline, .button: return .headline
        case .body: return .body
        case .subheadline: return .subheadline
        case .footnote: return .footnote
        case .caption: return .caption
        }
    }

    func spec(in typography: CertificateAppearance.Typography) -> CertificateFontSpec {
        switch self {
        case .largeTitle: return typography.largeTitle
        case .title: return typography.title
        case .headline: return typography.headline
        case .body: return typography.body
        case .subheadline: return typography.subheadline
        case .button: return typography.button
        case .footnote: return typography.footnote
        case .caption: return typography.caption
        }
    }
}

struct CertificateTextModifier: ViewModifier {
    @Environment(\.certificateAppearance) private var appearance
    let role: CertificateTextRole
    let color: Color?

    func body(content: Content) -> some View {
        let spec = role.spec(in: appearance.typography)
        let resolvedColor = color ?? defaultColor
        content
            .font(spec.font(relativeTo: role.textStyle))
            .lineSpacing(spec.lineSpacing)
            .foregroundColor(resolvedColor)
    }

    private var defaultColor: Color {
        switch role {
        case .footnote, .caption: return appearance.colors.textSecondary
        default: return appearance.colors.textPrimary
        }
    }
}

struct CertificatePrimaryButtonStyle: ButtonStyle {
    @Environment(\.certificateAppearance) private var appearance
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let bg = isEnabled ? appearance.colors.primaryButtonBackground : appearance.colors.primaryButtonDisabledBackground
        let fg = isEnabled ? appearance.colors.primaryButtonForeground : appearance.colors.primaryButtonDisabledForeground
        let spec = appearance.typography.button

        return configuration.label
            .font(spec.font(relativeTo: .headline))
            .foregroundColor(fg)
            .frame(maxWidth: .infinity, minHeight: appearance.layout.buttonHeight)
            .padding(.horizontal, 16)
            .background(
                RoundedRectangle(cornerRadius: appearance.layout.buttonCornerRadius, style: .continuous)
                    .fill(bg.opacity(configuration.isPressed && isEnabled ? 0.86 : 1.0))
            )
            .scaleEffect(configuration.isPressed && isEnabled ? 0.985 : 1.0)
            .animation(.easeOut(duration: 0.14), value: configuration.isPressed)
    }
}

struct CertificateSecondaryButtonStyle: ButtonStyle {
    @Environment(\.certificateAppearance) private var appearance
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let fg = isEnabled ? appearance.colors.secondaryButtonForeground : appearance.colors.textDisabled
        let spec = appearance.typography.button

        return configuration.label
            .font(spec.font(relativeTo: .headline))
            .foregroundColor(fg)
            .frame(maxWidth: .infinity, minHeight: max(44, appearance.layout.buttonHeight - 4))
            .padding(.horizontal, 16)
            .background(
                RoundedRectangle(cornerRadius: appearance.layout.buttonCornerRadius, style: .continuous)
                    .fill(appearance.colors.secondaryButtonBackground.opacity(configuration.isPressed ? 0.7 : 1.0))
            )
            .overlay(
                RoundedRectangle(cornerRadius: appearance.layout.buttonCornerRadius, style: .continuous)
                    .strokeBorder(appearance.colors.secondaryButtonBorder, lineWidth: appearance.colors.secondaryButtonBorder == .clear ? 0 : 1)
            )
    }
}

struct CertificateInputModifier: ViewModifier {
    @Environment(\.certificateAppearance) private var appearance
    var hasError: Bool = false

    func body(content: Content) -> some View {
        let borderColor = hasError ? appearance.colors.borderError : appearance.colors.border
        content
            .font(appearance.typography.body.font(relativeTo: .body))
            .foregroundColor(appearance.colors.textPrimary)
            .padding(.horizontal, 14)
            .padding(.vertical, 13)
            .background(
                RoundedRectangle(cornerRadius: appearance.layout.inputCornerRadius, style: .continuous)
                    .fill(appearance.colors.inputBackground)
            )
            .overlay(
                RoundedRectangle(cornerRadius: appearance.layout.inputCornerRadius, style: .continuous)
                    .strokeBorder(borderColor, lineWidth: appearance.layout.inputBorderWidth)
            )
    }
}

struct CertificateCardModifier: ViewModifier {
    @Environment(\.certificateAppearance) private var appearance
    var highlighted: Bool = false

    func body(content: Content) -> some View {
        let borderColor = highlighted ? appearance.colors.accent : appearance.colors.border
        let borderWidth: CGFloat = highlighted ? max(1.5, appearance.layout.cardBorderWidth) : appearance.layout.cardBorderWidth
        content
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: appearance.layout.cardCornerRadius, style: .continuous)
                    .fill(appearance.colors.secondaryBackground)
            )
            .overlay(
                RoundedRectangle(cornerRadius: appearance.layout.cardCornerRadius, style: .continuous)
                    .strokeBorder(borderColor, lineWidth: borderWidth)
            )
    }
}

extension View {
    func certificateText(_ role: CertificateTextRole, color: Color? = nil) -> some View {
        modifier(CertificateTextModifier(role: role, color: color))
    }

    func certificateInput(hasError: Bool = false) -> some View {
        modifier(CertificateInputModifier(hasError: hasError))
    }

    func certificateCard(highlighted: Bool = false) -> some View {
        modifier(CertificateCardModifier(highlighted: highlighted))
    }

    @ViewBuilder
    func certificateRootTheme(_ appearance: CertificateAppearance) -> some View {
        if let scheme = appearance.layout.preferredColorScheme {
            self
                .environment(\.certificateAppearance, appearance)
                .tint(appearance.colors.accent)
                .background(appearance.colors.background.ignoresSafeArea())
                .preferredColorScheme(scheme)
        } else {
            self
                .environment(\.certificateAppearance, appearance)
                .tint(appearance.colors.accent)
                .background(appearance.colors.background.ignoresSafeArea())
        }
    }
}
#endif
