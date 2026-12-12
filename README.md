# DatilCertificates for iOS

DatilCertificates sells and issues an electronic signature certificate inside the partner's iOS app. The app shows one SwiftUI view. The customer chooses a certificate, the app collects the price with its own payment flow or gives the certificate away, and the SDK does the rest on the device: consent, phone confirmation, the civil registry check, the face check, the spoken declaration when Datil asks for one, issuance and the saved copy. Datil invoices the customer for a sale and the partner for a gift. The partner needs no server integration and the customer opens no web page.

The package supports iOS 15 or later and Xcode 26.1 or later. `DatilCertificates.version` names this release, and the SDK sends it with every request.

## What your app does and what the SDK does

| Responsibility | Your app (or the example app) | SDK (`CertificateFlowView`) |
|---|---|---|
| Configuration | Calls `DatilCertificates.configure(publishableKey:partnerSlug:)` once at launch. *(The Settings screen exists only in the example app to test keys and IDs.)* | Detects `test` vs. `production` from the key prefix and connects to `https://<slug>.datil.id`. |
| Entry and appearance | Presents `CertificateFlowView` with `CertificateCustomer` and `CertificateAppearance`. | Loads the catalog and shows the certificate chooser. |
| Payment or gift | Runs its own payment flow in `collect` and returns a unique transaction id *(the example app returns a simulated UUID without charging)*, or passes `CertificateGift`. | Persists the pending sale on the device as soon as `collect` returns so a restart resumes without charging again. |
| Attestation and ceremony | — | Proves the app with Apple App Attest, opens the sale, and runs the full native ceremony: phone, consent, civil registry, liveness, declaration/review, issuance, and `.p12` verification. |
| Completion | Handles `onFinished(CertificateOutcome)` and `onCancel()`. | Clears the pending sale once delivery is confirmed. |

## Register the app

In the partner portal, open `https://<partner-slug>.datil.id/admin/partner` and go to **Aplicaciones**. Register each app once per environment with:

- a name. The customer sees it in Datil's email when a review finishes ("Vuelve a la app de …");
- **Pruebas** or **Producción**;
- the Apple Team ID (ten characters, from developer.apple.com → Membership);
- the bundle ID of the app.

The portal shows the app's publishable key: `dtl_pk_test_…` or `dtl_pk_live_…`. The key is public and safe to ship in the app. Datil accepts it only from a genuine build of that Team ID and bundle ID, which Apple proves on each device with App Attest.

## Set up the Xcode project

1. Add this directory as a local Swift package (File → Add Package Dependencies → Add Local) and link **DatilCertificates** to the app target.
2. Under Signing & Capabilities, add **App Attest**. Set the entitlement `com.apple.developer.devicecheck.appattest-environment` to `production` for TestFlight and App Store builds. A production key refuses a development build. A test key accepts both.
3. Add these Info.plist keys:

| Key | Example text |
|---|---|
| `NSCameraUsageDescription` | La cámara confirma que eres tú y graba tu declaración. |
| `NSMicrophoneUsageDescription` | El micrófono graba tu declaración en voz alta. |
| `NSLocationWhenInUseUsageDescription` | Optional. Add it only if the portal asks for the customer's location at the face check. |

## Show the sale

Configure once at launch:

```swift
import DatilCertificates

try DatilCertificates.configure(publishableKey: "dtl_pk_live_…", partnerSlug: "<partner-slug>")
```

Present the flow where the customer buys the certificate:

```swift
CertificateFlowView(
    customer: CertificateCustomer(nationalID: user.cedula, email: user.email, name: user.fullName),
    appearance: appearance,
    collect: { quote in
        // Charge quote.totalCents (USD, tax included) with the app's own payment flow.
        // Return the payment's transaction id. Throw to stop without a sale.
        try await payments.charge(cents: quote.totalCents, concept: quote.name).transactionID
    },
    onFinished: { outcome in
        // outcome.reference is the transaction id that collect returned.
        // outcome.saved tells whether the customer saved the certificate.
    },
    onCancel: { dismiss() }
)
```

`customer` is optional. The SDK asks for any missing cédula or email. Datil checks the person against the civil registry, so the name is only a hint.

`collect` must return an id that is unique for each charge. A retry with the same id opens the same sale and never a second one. The SDK keeps the sale on the device after `collect` returns. If the app closes, the next presentation of `CertificateFlowView` continues that sale without calling `collect` again.

`CertificateAppearance` sets the accent color, the background and the screen titles. Datil supplies the legal text and the footer.

## Give the certificate away

The partner can also give the certificate to its customer. Datil then charges the partner's Datil balance, or its credit line, and invoices the partner. The customer sees no price.

Allow gifts for the app first: in **Aplicaciones**, switch **Obsequios** to **Permitidos**. Then present the gift flow:

```swift
CertificateFlowView(
    gift: CertificateGift(
        customer: CertificateCustomer(nationalID: user.cedula, email: user.email, name: user.fullName),
        reference: giftID  // the app's own id for this gift, unique per gift
    ),
    appearance: appearance,
    onFinished: { outcome in /* outcome.reference is giftID */ },
    onCancel: { dismiss() }
)
```

The app must give the cédula of its signed-in customer. Datil still checks that person against the civil registry and the face check, so only that person can complete the gift. A retry with the same `reference` continues the same gift and is charged once.

When the balance and the credit line do not cover a gift, the SDK says the gift is not available now and keeps it. The next presentation tries again.

## Reviews

Datil reviews some requests before it issues the certificate. A customer of 65 or older is always reviewed. A fraud signal also causes a review. While the review is open the SDK shows a waiting screen and checks every ten seconds. When the customer closes the app, Datil emails the decision and, on approval, tells them to go back to your app. A rejected request shows its own screen and ends the sale. The next presentation of `CertificateFlowView` continues from where the customer stopped.

Some requests also need a short spoken declaration: the customer reads a sentence to the front camera, for up to 20 seconds. Datil asks for it for a customer of 65 or older, when the face check scores close to the limit, after several face attempts, on a shared device, or when the portal requires it for every sale.

## Test

A test key runs the same screens and steps as production. Datil invoices nothing, charges no balance for a gift, sends no SMS, consults no registry and issues nothing from its CA. The certificate is made on the phone and is valid for one day.

A test sale takes only the test cédulas. Each one leads to a fixed result, so you can see every screen your customers can reach:

| Cédula | Result |
|---|---|
| `0000000001` | Passes every step |
| `0000000002` | The registry refuses the código dactilar |
| `0000000003` | The first face check does not match; the next one passes |
| `0000000004` | Asks for the spoken declaration |
| `0000000005` | Goes to review and is approved after one minute. The approval email tells the customer to go back to your app |
| `0000000006` | Goes to review and is rejected after one minute |

In a test sale:

- the phone code is always `000000`, and the screen shows it;
- any código dactilar of six to ten letters and digits passes, except with `0000000002`;
- the camera runs a real liveness check, so the face must be a live person in front of the phone. Datil compares it with no photo and keeps no image;
- the declaration clip is checked and discarded.

The face check and the declaration need a physical iPhone. On the simulator a test sale runs up to the face check.

The example app in `Example/CertificateSample.xcodeproj` acts as a partner app. Open it, select the CertificateSample scheme and an iPhone, and press Run. On a physical iPhone, set your team under Signing & Capabilities first.

1. Tap the gear button. It shows the sample's bundle ID and Team ID, each with a copy button: register them as a test app in your portal. To try gifts, allow gifts for that app.
2. Enter the test publishable key and the partner slug, choose a test cédula and enter an email. The sample keeps them.
3. On the home screen, tap **Comprar firma electrónica** or **Recibe tu firma de regalo**. The sample's `collect` returns a new id without charging.

At the end of a test sale, the SDK generates `Datil-PRUEBA.p12` locally (valid for one day, not legally valid), verifies the copy saved to Files, and calls `onFinished` with `CertificateOutcome(reference: <id>, saved: true)`.

### Test vs. production

| Aspect | Test (`dtl_pk_test_…`) | Production (`dtl_pk_live_…`) |
|---|---|---|
| Portal (`partnerSlug`) | `https://<slug>.datil.id` | Same `https://<slug>.datil.id` |
| Portal registration | Register in **Pruebas** (enable **Obsequios** for gifts) | Register separately in **Producción** (enable **Obsequios** for gifts) |
| App Attest entitlement | Accepts `development` and `production` | Requires `com.apple.developer.devicecheck.appattest-environment` = `production` (TestFlight / App Store) |
| Device | Simulator up to the face check; physical iPhone for the full flow | Physical iPhone only |
| National IDs | Test IDs only (`0000000001`–`0000000006`) | Real Ecuadorian national IDs |
| Issued certificate | Local self-signed (`Datil-PRUEBA.p12`), valid 1 day | Issued by Datil's CA |

## Troubleshooting "No pudimos continuar"

The **No pudimos continuar** screen appears when loading the catalog (`GET /sdk/v1/challenge`, `GET /sdk/v1/products`) or opening the sale (`POST /sdk/v1/devices`, `POST /sdk/v1/sales`) fails.

Filter the Xcode console by subsystem `com.datil.certificates` to see the exact endpoint, HTTP status, and server error code:

| HTTP status | JSON error | Common cause |
|---|---|---|
| `401` | `unknown_app` | Wrong or inactive publishable key or `partnerSlug` |
| `422` | `attestation_refused` | Team ID or Bundle ID mismatch, missing App Attest capability, or a `live` key in a development build |
| `403` | `device_proof_refused` | Device assertion validation failed, or app credential/limit restriction |

The SDK stores the pending sale (`com.datil.certificates.pending.<key>`) and App Attest key (`com.datil.certificates.attest.<key>`) in `UserDefaults`. Reinstall the app or clear those keys after changing Team ID/Bundle ID or to discard an interrupted test sale.

## Settlement

Datil finance sets a collection limit for the partner. Each production sale counts its total against that limit. A gift does not count against it: Datil charges the gift to the partner's balance when the customer starts the ceremony. Datil issues the customer's invoice with the fiscal details collected during the ceremony. Finance matches each partner deposit to the transaction ids it covers and releases the limit. One deposit can cover many sales.

## Server integration

A partner that prefers to open each sale from its own backend can still do so. The backend calls `POST /api/v1/certificate-requests` with its server credential and gives the returned one-time URL to `CertificateSession(handoff:partnerSlug:)`. `CertificateFlowView` needs neither.
