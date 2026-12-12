@testable import DatilCertificates
import XCTest

final class AppearanceTests: XCTestCase {
    func testHexParsingSupportsRGBAndRGBA() throws {
        let roma = try XCTUnwrap(CertificateRGBA(hex: "#D2006E"))
        XCTAssertEqual(roma.red, 210.0 / 255.0, accuracy: 0.001)
        XCTAssertEqual(roma.green, 0.0, accuracy: 0.001)
        XCTAssertEqual(roma.blue, 110.0 / 255.0, accuracy: 0.001)
        XCTAssertEqual(roma.opacity, 1.0, accuracy: 0.001)

        let alpha = try XCTUnwrap(CertificateRGBA(hex: "160F4180"))
        XCTAssertEqual(alpha.opacity, 128.0 / 255.0, accuracy: 0.001)

        XCTAssertNil(CertificateRGBA(hex: "not-a-color"))
    }

    func testFontSpecResolvesPostScriptNamesForCustomFamilies() {
        let semibold = CertificateFontSpec(family: "Manrope", size: 32, weight: .semibold, tracking: -0.3)
        XCTAssertEqual(semibold.resolvedFontName, "Manrope-SemiBold")

        let regular = CertificateFontSpec(family: "Nunito Sans", size: 17, weight: .regular)
        XCTAssertEqual(regular.resolvedFontName, "NunitoSans-Regular")

        let explicit = CertificateFontSpec(family: "Manrope", postScriptName: "CustomPS", size: 15, weight: .medium)
        XCTAssertEqual(explicit.resolvedFontName, "CustomPS")

        let system = CertificateFontSpec(size: 17, weight: .regular)
        XCTAssertNil(system.resolvedFontName)
    }

    func testDesignTokensDecodesNativeSwiftUISnapshot() throws {
        let json = """
        {
          "nativeSwiftUI": {
            "schemaVersion": "1.0",
            "colors": {
              "color-general/background/primary": {
                "colorSpace": "sRGB",
                "modes": {
                  "light": {"red": 0.988, "green": 0.988, "blue": 0.992, "opacity": 1.0},
                  "dark": {"red": 0.047, "green": 0.067, "blue": 0.114, "opacity": 1.0}
                }
              },
              "color-libraries/component-core/button/solid/primary/surface-default": {
                "colorSpace": "sRGB",
                "modes": {
                  "light": {"red": 0.8235, "green": 0.0, "blue": 0.4314, "opacity": 1.0},
                  "dark": {"red": 0.8235, "green": 0.0, "blue": 0.4314, "opacity": 1.0}
                }
              }
            },
            "typography": {
              "iOS/Emphasis/Large Title": {
                "fontFamily": "Manrope",
                "fontSizePoints": 32,
                "fontWeight": "semibold",
                "trackingPoints": -0.3,
                "lineHeightMultiplier": 1.2,
                "uppercase": false
              }
            }
          }
        }
        """

        let tokens = try CertificateDesignTokens.decode(from: Data(json.utf8))
        let bg = try XCTUnwrap(tokens.colors["color-general/background/primary"])
        XCTAssertEqual(bg.light.red, 0.988, accuracy: 0.001)
        XCTAssertEqual(bg.dark.blue, 0.114, accuracy: 0.001)

        let title = try XCTUnwrap(tokens.typography["iOS/Emphasis/Large Title"])
        XCTAssertEqual(title.family, "Manrope")
        XCTAssertEqual(title.size, 32)
        XCTAssertEqual(title.weight, .semibold)
        XCTAssertEqual(title.tracking, -0.3)
        XCTAssertEqual(title.resolvedFontName, "Manrope-SemiBold")
    }

    func testDesignTokensDecodesFlatSchemaWithLayout() throws {
        let json = """
        {
          "colors": {
            "background": {"light": "#FCFCFD", "dark": "#0C111D"},
            "primaryButtonBackground": "#160F41",
            "primaryButtonForeground": "#FFFFFF"
          },
          "typography": {
            "largeTitle": {"family": "Manrope", "size": 32, "weight": "semibold", "tracking": -0.3}
          },
          "layout": {
            "buttonCornerRadius": 24,
            "buttonHeight": 52,
            "pinPrimaryActionToBottom": true
          }
        }
        """

        let tokens = try CertificateDesignTokens.decode(from: Data(json.utf8))
        let primary = try XCTUnwrap(tokens.colors["primaryButtonBackground"])
        XCTAssertEqual(primary.light.blue, 0x41 / 255.0, accuracy: 0.001)
        XCTAssertEqual(tokens.layout?.buttonCornerRadius, 24)
        XCTAssertEqual(tokens.layout?.pinPrimaryActionToBottom, true)
    }
}
