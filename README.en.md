> Léelo en [Español](README.md).

# iOS SDK: sell certificates inside your app

DatilCertificates sells and issues an electronic signature certificate inside your iOS app. Your app shows one view, `CertificateFlowView`. The customer chooses a certificate and your app collects the price with its own payment flow, or gives the certificate away. Then the SDK does the rest on the phone: consent, phone confirmation, the civil registry check, the face check, the spoken declaration when Datil asks for one, issuance and the copy saved to Files.

Your company needs no server and no API integration, and the customer opens no web page. For a sale, Datil invoices the customer and your company settles what it collected. For a gift, Datil charges your balance and invoices you.

The SDK needs iOS 15 and Xcode 26.1 or later. Download it from your partner portal, under **Aplicaciones**. The portal shows the version and the file's SHA-256; check it with `shasum -a 256 DatilCertificates-<version>.zip`.

## What your app does and what the SDK does

| Responsibility | Your app (or the example app) | SDK (`CertificateFlowView`) |
| --- | --- | --- |
| Configuration | Calls `DatilCertificates.configure(publishableKey:partnerSlug:)` once at launch. *(The Settings screen exists only in the example app to try different keys and test IDs.)* | Detects the environment (`test` or `production`) from the key prefix and connects to `https://<slug>.datil.id`. |
| Entry and appearance | Presents `CertificateFlowView` with `CertificateCustomer` (optional for a sale, required for a gift) and `CertificateAppearance`. | Loads the product catalog and shows the certificate chooser. |
| Payment or gift | For a sale, runs its own payment flow in `collect` and returns a unique transaction id *(the example app returns a simulated UUID without charging)*. For a gift, passes `CertificateGift` with its `reference`. | Saves the pending sale on the phone as soon as `collect` returns so the flow resumes without charging again if the app closes. |
| Attestation and ceremony | — | Proves the app's authenticity with Apple App Attest, opens the sale, and runs the entire native flow: phone, consent, civil registry, liveness, declaration/review, issuance, and `.p12` file verification. |
| Completion | Receives `onFinished(CertificateOutcome)` with `reference` and `saved`, or `onCancel()`, and dismisses the view. | Clears the pending sale once delivery is confirmed. |

### Step-by-step flow

When `CertificateFlowView` starts successfully, the customer walks through these screens inside the SDK:

1. **Certificate chooser** (*Tu certificado de firma electrónica*): lists available certificates with USD prices including tax (or *Sin costo* for a gift), asks for national ID or email only if the app did not pass them, and shows **Pagar $…** or **Recibir mi certificado**.
2. **Opening the sale** (*Preparando tu certificado…*): after `collect` (or when starting a gift), the SDK attests the app with App Attest and opens the session with Datil.
3. **Phone confirmation** (*Confirma tu celular*): sends and verifies the six-digit SMS code.
4. **Consent**: reviews the certificate email and accepts the legal documents.
5. **Identity check** (*Verifica tu identidad*): enters the civil registry fingerprint code (and optionally includes RUC).
6. **Liveness check**: front-camera face verification.
7. **Conditional steps**: spoken declaration, name confirmation, or review waiting screen, when required.
8. **Issuance**: the customer sets a password of at least eight characters and the certificate is created on the device.
9. **Save and verify the copy** (*Guarda tu certificado*): the customer accepts the delivery statements, saves the `.p12` file to Files, and selects it again to verify the copy. Once confirmed, the SDK calls `onFinished`.

## Register your app

In your partner portal (`https://<slug>.datil.id/admin/partner`), open **Aplicaciones** and register each app once per environment:

| Field | Value |
| --- | --- |
| Name | The app's name as your customer knows it. Datil uses it in the notice email: "Go back to the … app to continue". |
| Environment | **Pruebas** (test) or **Producción** (production) |
| Apple Team ID | Ten characters, at developer.apple.com → Membership |
| Bundle ID | The app's identifier, for example `com.company.app` |

The portal shows the **publishable key**: `dtl_pk_test_…` or `dtl_pk_live_…`. The key goes inside the app and is not a secret. Datil accepts it only from a genuine build of that app, and Apple proves this on each phone with App Attest.

## Set up the Xcode project

1. In Xcode open **File → Add Package Dependencies…** and add `https://github.com/datil/datil-certificates-ios` (version `1.1.1` or later). Link **DatilCertificates** to your app target.
2. Under Signing & Capabilities, add **App Attest**. For TestFlight and the App Store, set `com.apple.developer.devicecheck.appattest-environment` to `production`. A production key refuses a development build; a test key accepts both.
3. Add these Info.plist keys:

| Key | Suggested text |
| --- | --- |
| `NSCameraUsageDescription` | La cámara confirma que eres tú y graba tu declaración. |
| `NSMicrophoneUsageDescription` | El micrófono graba tu declaración en voz alta. |
| `NSLocationWhenInUseUsageDescription` | Optional. Only when your portal asks for the customer's location at the face check. |

## Show the sale

Configure the SDK once, at launch:

```swift
import DatilCertificates

try DatilCertificates.configure(publishableKey: "dtl_pk_live_…", partnerSlug: "<slug>")
```

Present the view where the customer buys the certificate:

```swift
CertificateFlowView(
    customer: CertificateCustomer(nationalID: user.cedula,
                                  email: user.email,
                                  name: user.fullName),
    appearance: appearance,
    collect: { quote in
        // Charge quote.totalCents (USD, tax included) with your payment flow.
        // Return the transaction id. Throw to stop without a sale.
        try await payments.charge(cents: quote.totalCents, concept: quote.name).transactionID
    },
    onFinished: { outcome in
        // outcome.reference is the id that collect returned.
        // outcome.saved tells whether the customer saved the certificate.
    },
    onCancel: { dismiss() }
)
```

- `customer` is optional. The SDK asks for a missing cédula or email. Datil checks the person against the civil registry.
- `collect` must return an id that is unique for each charge. When the app retries with the same id, Datil opens the same sale and never a second one.
- The SDK keeps the sale on the phone as soon as `collect` returns. If the app closes, the next presentation of `CertificateFlowView` continues that sale without charging again.
- `CertificateAppearance` lets you customize colors (light & dark adaptive), custom typography, corner radii, borders, bottom-pinned primary actions, and screen copy. Datil supplies the legal text and the attribution footer.

## Customize the design

`CertificateAppearance` adapts every screen in the SDK to your app's design system without forking the package:

### 1. From Swift (colors, typography, and layout)

```swift
var appearance = CertificateAppearance()

// Adaptive light & dark colors
appearance.colors.background = .certificateHex("#FCFCFD", dark: "#0C111D")
appearance.colors.secondaryBackground = .certificateHex("#F5F6F8", dark: "#141924")
appearance.colors.inputBackground = .certificateHex("#FCFCFD", dark: "#141924")
appearance.colors.textPrimary = .certificateHex("#1F293D", dark: "#F5F5F5")
appearance.colors.textSecondary = .certificateHex("#515A73", dark: "#D0D2D4")
appearance.colors.accent = .certificateHex("#D2006E", dark: "#D2006E")
appearance.colors.primaryButtonBackground = .certificateHex("#160F41", dark: "#D2006E")
appearance.colors.primaryButtonForeground = .white
appearance.colors.primaryButtonDisabledBackground = .certificateHex("#F2F4F7", dark: "#191E29")
appearance.colors.primaryButtonDisabledForeground = .certificateHex("#98A2B3", dark: "#61646C")
appearance.colors.border = .certificateHex("#D0D5DD", dark: "#333741")
appearance.colors.borderFocused = .certificateHex("#0F62FE", dark: "#3F81FE")
appearance.colors.error = .certificateHex("#AE1820", dark: "#E14B53")

// Custom typography (register .ttf/.otf files under UIAppFonts in Info.plist)
appearance.typography.setFontFamily("Manrope")
appearance.typography.largeTitle = CertificateFontSpec(family: "Manrope", size: 32, weight: .semibold, tracking: -0.3)
appearance.typography.body = CertificateFontSpec(family: "Manrope", size: 17, weight: .regular)

// Geometry & sticky bottom primary button
appearance.layout.cardCornerRadius = 14
appearance.layout.inputCornerRadius = 12
appearance.layout.buttonCornerRadius = 12
appearance.layout.buttonHeight = 52
appearance.layout.cardBorderWidth = 1
appearance.layout.pinPrimaryActionToBottom = true
```

### 2. From a design-tokens JSON file

You can also load a design-system JSON file directly — supporting both Datil's flat schema (`colors`/`typography`/`layout`) and SwiftUI design-system snapshots (`nativeSwiftUI.colors` + `nativeSwiftUI.typography`):

```swift
let url = Bundle.main.url(forResource: "DesignSystem", withExtension: "json")!
var appearance = try CertificateAppearance.fromDesignTokens(data: Data(contentsOf: url))
appearance.layout.pinPrimaryActionToBottom = true
```

To use custom fonts (`Manrope`, `Nunito Sans`, etc.), bundle the `.ttf`/`.otf` files in your Xcode target and list them under `UIAppFonts` in `Info.plist`. The SDK scales them with Dynamic Type automatically.

## Give the certificate away

Your company can also give the certificate to its customer. Datil charges the gift to your Datil balance, or to your credit line, and invoices it to you. The customer sees no price.

First allow gifts for the app: in **Aplicaciones**, switch **Obsequios** to **Permitidos**. Then present the gift view:

```swift
CertificateFlowView(
    gift: CertificateGift(
        customer: CertificateCustomer(nationalID: user.cedula,
                                      email: user.email,
                                      name: user.fullName),
        reference: giftID  // your app's id for this gift, unique per gift
    ),
    appearance: appearance,
    onFinished: { outcome in /* outcome.reference is giftID */ },
    onCancel: { dismiss() }
)
```

- The app must give the cédula of its signed-in customer. Datil still checks that person against the civil registry and the face check, so only that person can complete the gift.
- When the app retries with the same `reference`, it continues the same gift, and Datil charges it once.
- When your balance and credit line do not cover the gift, the SDK tells the customer the gift is not available now and keeps it. The next presentation tries again.

## Review and declaration

Datil reviews some requests before it issues the certificate. A customer of 65 or older is always reviewed, and a fraud alert also causes a review.

Some requests also need a short spoken declaration: the customer reads a sentence to the front camera, for up to 20 seconds. Datil asks for it for a customer of 65 or older, when the face check scores close to the limit, after several attempts, on a shared device, or when your portal requires it for every sale.

While a review is open, the SDK shows a waiting screen and checks every ten seconds. If the customer closes the app, Datil emails them the decision. On approval the email asks them to go back to your app, and the next presentation of `CertificateFlowView` continues from where they stopped. On rejection the SDK shows the rejection screen and the sale ends.

## Testing

A test key runs the same screens and steps as production. Datil invoices nothing, charges no balance for a gift, sends no SMS, consults no registry, and its CA issues nothing. The certificate is made on the phone and is valid for one day.

A test sale takes only the test cédulas. Each one leads to a fixed result, so you can see every screen your customers can reach:

| Cédula | Result |
| --- | --- |
| `0000000001` | Passes every step |
| `0000000002` | The civil registry refuses the código dactilar |
| `0000000003` | The first face match fails; the next one passes |
| `0000000004` | Asks for the spoken declaration |
| `0000000005` | Goes to review and is approved after one minute. The email asks the customer to go back to your app |
| `0000000006` | Goes to review and is rejected after one minute |

In a test sale:

- the phone code is always `000000`, and the screen shows it;
- any código dactilar of six to ten letters and digits passes, except with `0000000002`;
- the camera runs a real liveness check, so the face must be a live person in front of the phone. Datil compares it with no photo and keeps no image;
- the declaration clip is checked and discarded.

The face check and the declaration need a physical iPhone. On the simulator a test sale runs up to the face check.

The SDK's example app (`Example/CertificateSample.xcodeproj`) acts as a partner app. On a physical iPhone, first set your team under Signing & Capabilities. Tap the settings button: it shows the example's bundle ID and Team ID, each with a copy button. Register them as a test app in your portal, and allow gifts if you want to try them. Then enter the test key and the partner slug, choose a test cédula and enter an email; the example keeps them. On the home screen, tap **Comprar firma electrónica** or **Recibe tu firma de regalo**. Its `collect` returns a new id without charging.

At the end of a test sale, the SDK generates `Datil-PRUEBA.p12` locally (valid for one day, not legally valid), verifies the copy saved to Files, and calls `onFinished` with `CertificateOutcome(reference: <id>, saved: true)`.

### Test vs. production

The SDK detects the environment from the key prefix (`dtl_pk_test_` or `dtl_pk_live_`), but moving to production requires registering the app for that environment and shipping a production build:

| Aspect | Test (`dtl_pk_test_…`) | Production (`dtl_pk_live_…`) |
| --- | --- | --- |
| Portal (`partnerSlug`) | `https://<slug>.datil.id` | Same `https://<slug>.datil.id` |
| Portal registration under **Aplicaciones** | One app in **Pruebas** (enable **Obsequios** to test gifts) | A separate app in **Producción** (enable **Obsequios** if using gifts) |
| App Attest entitlement | Accepts `development` and `production` | Requires `com.apple.developer.devicecheck.appattest-environment` set to `production` (TestFlight / App Store) |
| Device | Simulator up to the face check; physical iPhone for the full flow | Physical iPhone only |
| National IDs | Test IDs only (`0000000001`–`0000000006`) | Real Ecuadorian national IDs |
| Invoicing, limit, and balance | No invoicing, no collection limit or balance charges | Invoices and draws from collection limit (sale) or balance/credit line (gift) |
| Issued certificate | Local self-signed (`Datil-PRUEBA.p12`), valid 1 day, not legally valid | Issued by Datil's CA |

## Settlement

Datil gives your company a collection limit. Each production sale counts its total against that limit. Gifts do not use the limit: Datil charges them to your balance when the customer starts the verification. Your company deposits what it collected, and Datil matches each deposit to the transaction ids it covers; one deposit can cover many sales.

## Errors the customer sees

| Message | Cause |
| --- | --- |
| Este dispositivo no puede verificar la app. | A production key on a simulator or in a development build |
| Este pago ya se usó para otra solicitud. | `collect` returned an id already used for another product or person |
| En pruebas usa una cédula de prueba, como 0000000001. | A test key with a real cédula |
| Tu pago está registrado. Intenta de nuevo para continuar con tu certificado. | A network failure or server refusal while opening the sale (`/sdk/v1/devices` or `/sdk/v1/sales`). A retry does not charge again. |
| Esta app todavía no puede regalar certificados. | A gift from an app without gifts allowed |
| Tu certificado de regalo no está disponible en este momento. Intenta de nuevo más tarde. | Your balance and credit line do not cover the gift |
| No hay certificados disponibles en este momento. | The portal has no active individual certificate products |

### Troubleshooting "No pudimos continuar"

The **No pudimos continuar** screen appears at two points in `CertificateFlowView`: when loading the catalog (`GET /sdk/v1/challenge` and `GET /sdk/v1/products`) or when opening the sale (`POST /sdk/v1/devices` and `POST /sdk/v1/sales`).

When the subtitle is generic (*Revisa tu conexión e intenta de nuevo.* or *Tu pago está registrado…*), the most common server responses are:

| HTTP status | JSON error | Common cause |
| --- | --- | --- |
| `401` | `unknown_app` | Wrong or inactive publishable key or `partnerSlug`, or trailing whitespace |
| `422` | `attestation_refused` | Team ID or Bundle ID does not match the portal registration, missing App Attest capability, or a `live` key in a development build |
| `403` | `device_proof_refused` | Device assertion validation failed, or app credential/limit restriction |

To inspect the exact response during development:

- In the Xcode console, filter by subsystem `com.datil.certificates`: the SDK logs the endpoint, HTTP status, and server error code (`unknown_app`, `attestation_refused`, `device_proof_refused`, etc.), as well as any App Attest or network error. You can also inspect requests to `https://<slug>.datil.id/sdk/v1/*` with an HTTP proxy.
- The SDK stores the pending sale (`com.datil.certificates.pending.<key>`) and the App Attest key (`com.datil.certificates.attest.<key>`) in `UserDefaults`. If you change Team ID or Bundle ID, or want to discard an interrupted test sale, reinstall the app or clear those keys.

If you need Datil support to check a refusal, send:

1. A screenshot with the exact subtitle and when it appeared (before seeing products, or after tapping **Pagar** / **Recibir mi certificado**).
2. The `partnerSlug` and registered app name (or the prefix and last six characters of the publishable key).
3. The exact Team ID and Bundle ID of the build.
4. Whether it ran on a physical iPhone or simulator, and the build type (Xcode Debug, TestFlight, or App Store).
5. The approximate time of the attempt (with time zone).
