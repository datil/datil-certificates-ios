> Read this in [English](README.en.md).

# SDK de iOS: vende certificados dentro de tu app

DatilCertificates vende y emite un certificado de firma electrónica dentro de tu app de iOS. Tu app muestra una sola vista, `CertificateFlowView`. El cliente elige el certificado y tu app lo cobra con su propio flujo de pago, o se lo regala. Después, el SDK hace todo en el teléfono: el consentimiento, la confirmación del celular, la consulta al Registro Civil, la prueba de vida, la declaración cuando Datil la pide, la emisión y la copia guardada en Archivos.

Tu empresa no necesita servidor ni integración de API, y el cliente no abre ninguna página web. En una venta, Datil factura al cliente y tu empresa liquida lo recaudado. En un regalo, Datil cobra a tu saldo y te factura a ti.

El SDK requiere iOS 15 y Xcode 26.1 o posterior. Lo descargas desde tu portal de socio, en **Aplicaciones**. El portal muestra la versión y el SHA-256 del archivo; compruébalo con `shasum -a 256 DatilCertificates-<versión>.zip`.

## Qué hace tu app y qué hace el SDK

| Responsabilidad | Tu app (o la app de ejemplo) | SDK (`CertificateFlowView`) |
| --- | --- | --- |
| Configuración | Llama una vez a `DatilCertificates.configure(publishableKey:partnerSlug:)` al iniciar. *(La pantalla de Ajustes existe solo en la app de ejemplo para probar distintas claves y cédulas.)* | Detecta el ambiente (`test` o `production`) por el prefijo de la clave y se conecta a `https://<slug>.datil.id`. |
| Inicio y apariencia | Presenta `CertificateFlowView` con `CertificateCustomer` (opcional en venta, obligatorio en regalo) y `CertificateAppearance`. | Carga el catálogo de productos y muestra el selector de certificado. |
| Cobro o regalo | En venta, ejecuta su propio flujo de pago en `collect` y devuelve un ID de transacción único *(la app de ejemplo devuelve un UUID simulado sin cobrar)*. En regalo, pasa `CertificateGift` con su `reference`. | Guarda la venta pendiente en el teléfono apenas `collect` termina para reanudar sin volver a cobrar si la app se cierra. |
| Autenticación y ceremonia | — | Prueba la autenticidad de la app con Apple App Attest, abre la venta y ejecuta todo el flujo nativo: celular, consentimiento, Registro Civil, prueba de vida, declaración/revisión, emisión y verificación del archivo `.p12`. |
| Cierre | Recibe `onFinished(CertificateOutcome)` con `reference` y `saved`, o `onCancel()`, y cierra la vista. | Limpia la venta pendiente al completar la entrega. |

### Recorrido paso a paso

Al abrir `CertificateFlowView` correctamente, el cliente recorre estas pantallas dentro del SDK:

1. **Selector de certificado** (*Tu certificado de firma electrónica*): lista los certificados disponibles con precio en USD IVA incluido (o *Sin costo* en regalo), pide cédula o correo solo si la app no los pasó, y muestra **Pagar $…** o **Recibir mi certificado**.
2. **Apertura de la venta** (*Preparando tu certificado…*): tras `collect` (o al iniciar un regalo), el SDK valida la app con App Attest y abre la sesión con Datil.
3. **Confirma tu celular**: envío e ingreso del código SMS de seis dígitos.
4. **Consentimiento**: revisión del correo del certificado y aceptación de los documentos legales.
5. **Verifica tu identidad**: ingreso del código dactilar del Registro Civil (y opción de incluir RUC).
6. **Prueba de vida**: verificación facial con la cámara frontal.
7. **Pasos condicionales**: declaración en voz alta, confirmación de nombre o espera de revisión, cuando apliquen.
8. **Emisión**: el cliente define una contraseña de al menos ocho caracteres y el certificado se genera en el dispositivo.
9. **Guarda tu certificado y comprueba la copia**: el cliente acepta las declaraciones de entrega, guarda el archivo `.p12` en Archivos y vuelve a seleccionarlo para confirmar la copia. Al confirmar, el SDK llama a `onFinished`.

## Registra tu app

En tu portal de socio (`https://<slug>.datil.id/admin/partner`), abre **Aplicaciones** y registra cada app una vez por ambiente:

| Campo | Qué poner |
| --- | --- |
| Nombre | El nombre de la app como lo conoce tu cliente. Datil lo usa en el correo de aviso: «Vuelve a la app de … para continuar». |
| Ambiente | **Pruebas** o **Producción** |
| Team ID de Apple | Diez caracteres, en developer.apple.com → Membership |
| Bundle ID | El identificador de la app, por ejemplo `com.empresa.app` |

El portal muestra la **clave publicable**: `dtl_pk_test_…` o `dtl_pk_live_…`. La clave va dentro de la app y no es secreta. Datil la acepta solo desde una compilación auténtica de esa app, y Apple lo comprueba en cada teléfono con App Attest.

## Prepara el proyecto de Xcode

1. En Xcode abre **File → Add Package Dependencies…** y agrega `https://github.com/datil/datil-certificates-ios` (versión `1.1.1` o superior). Enlaza **DatilCertificates** al target de tu app.
2. En Signing & Capabilities agrega **App Attest**. Para TestFlight y App Store, pon `com.apple.developer.devicecheck.appattest-environment` en `production`. La clave de producción rechaza una compilación de desarrollo; la clave de pruebas acepta las dos.
3. Agrega estas claves al Info.plist:

| Clave | Texto sugerido |
| --- | --- |
| `NSCameraUsageDescription` | La cámara confirma que eres tú y graba tu declaración. |
| `NSMicrophoneUsageDescription` | El micrófono graba tu declaración en voz alta. |
| `NSLocationWhenInUseUsageDescription` | Opcional. Solo si tu portal pide la ubicación del cliente en la prueba de vida. |

## Muestra la venta

Configura el SDK una vez, al abrir la app:

```swift
import DatilCertificates

try DatilCertificates.configure(publishableKey: "dtl_pk_live_…", partnerSlug: "<slug>")
```

Presenta la vista donde el cliente compra el certificado:

```swift
CertificateFlowView(
    customer: CertificateCustomer(nationalID: usuario.cedula,
                                  email: usuario.correo,
                                  name: usuario.nombre),
    appearance: apariencia,
    collect: { quote in
        // Cobra quote.totalCents (USD, IVA incluido) con tu flujo de pago.
        // Devuelve el ID de la transacción. Lanza un error para no abrir la venta.
        try await pagos.cobrar(centavos: quote.totalCents, concepto: quote.name).idTransaccion
    },
    onFinished: { resultado in
        // resultado.reference es el ID que devolvió collect.
        // resultado.saved indica si el cliente guardó el certificado.
    },
    onCancel: { cerrar() }
)
```

- `customer` es opcional. Si falta la cédula o el correo, el SDK los pide. Datil verifica a la persona con el Registro Civil.
- `collect` debe devolver un ID único por cobro. Si la app reintenta con el mismo ID, Datil abre la misma venta y nunca una segunda.
- El SDK guarda la venta en el teléfono apenas `collect` termina. Si la app se cierra, la próxima vez que muestres `CertificateFlowView` continúa esa venta sin cobrar de nuevo.
- `CertificateAppearance` personaliza por completo colores (claro y oscuro), tipografía propia, radios, bordes, botón fijo al pie y textos de pantalla. Datil conserva el texto legal y el pie de atribución.

## Personaliza el diseño

`CertificateAppearance` te permite adaptar el SDK al sistema de diseño de tu app sin modificar el paquete:

### 1. Desde Swift (colores, tipografía y layout)

```swift
var apariencia = CertificateAppearance()

// Colores adaptativos (claro y oscuro)
apariencia.colors.background = .certificateHex("#FCFCFD", dark: "#0C111D")
apariencia.colors.secondaryBackground = .certificateHex("#F5F6F8", dark: "#141924")
apariencia.colors.inputBackground = .certificateHex("#FCFCFD", dark: "#141924")
apariencia.colors.textPrimary = .certificateHex("#1F293D", dark: "#F5F5F5")
apariencia.colors.textSecondary = .certificateHex("#515A73", dark: "#D0D2D4")
apariencia.colors.accent = .certificateHex("#D2006E", dark: "#D2006E")
apariencia.colors.primaryButtonBackground = .certificateHex("#160F41", dark: "#D2006E")
apariencia.colors.primaryButtonForeground = .white
apariencia.colors.primaryButtonDisabledBackground = .certificateHex("#F2F4F7", dark: "#191E29")
apariencia.colors.primaryButtonDisabledForeground = .certificateHex("#98A2B3", dark: "#61646C")
apariencia.colors.border = .certificateHex("#D0D5DD", dark: "#333741")
apariencia.colors.borderFocused = .certificateHex("#0F62FE", dark: "#3F81FE")
apariencia.colors.error = .certificateHex("#AE1820", dark: "#E14B53")

// Tipografía propia (registra los .ttf/.otf en Info.plist -> UIAppFonts)
apariencia.typography.setFontFamily("Manrope")
apariencia.typography.largeTitle = CertificateFontSpec(family: "Manrope", size: 32, weight: .semibold, tracking: -0.3)
apariencia.typography.body = CertificateFontSpec(family: "Manrope", size: 17, weight: .regular)

// Geometría y botón principal fijo al pie
apariencia.layout.cardCornerRadius = 14
apariencia.layout.inputCornerRadius = 12
apariencia.layout.buttonCornerRadius = 12
apariencia.layout.buttonHeight = 52
apariencia.layout.cardBorderWidth = 1
apariencia.layout.pinPrimaryActionToBottom = true
```

### 2. Desde un archivo JSON de design tokens

También puedes cargar directamente un archivo JSON de tokens de diseño (tanto el formato plano `colors`/`typography`/`layout` como un snapshot nativo de SwiftUI `nativeSwiftUI.colors` + `nativeSwiftUI.typography`):

```swift
let url = Bundle.main.url(forResource: "DesignSystem", withExtension: "json")!
var apariencia = try CertificateAppearance.fromDesignTokens(data: Data(contentsOf: url))
apariencia.layout.pinPrimaryActionToBottom = true
```

Para usar tipografías personalizadas (`Manrope`, `Nunito Sans`, etc.), incluye los archivos `.ttf`/`.otf` en tu target de Xcode y decláralos en `Info.plist` bajo `UIAppFonts`. El SDK respeta Dynamic Type automáticamente.

## Regala el certificado

Tu empresa también puede regalar el certificado a su cliente. Datil cobra el regalo a tu saldo de Datil, o a tu línea de crédito, y te lo factura. El cliente no ve ningún precio.

Primero permite los regalos en la app: en **Aplicaciones**, cambia **Obsequios** a **Permitidos**. Después muestra la vista de regalo:

```swift
CertificateFlowView(
    gift: CertificateGift(
        customer: CertificateCustomer(nationalID: usuario.cedula,
                                      email: usuario.correo,
                                      name: usuario.nombre),
        reference: idRegalo  // el ID de tu app para este regalo, único por regalo
    ),
    appearance: apariencia,
    onFinished: { resultado in /* resultado.reference es idRegalo */ },
    onCancel: { cerrar() }
)
```

- La app debe indicar la cédula de su cliente con sesión iniciada. Datil igual verifica a esa persona con el Registro Civil y la prueba de vida, así que solo ella puede completar el regalo.
- Si la app reintenta con la misma `reference`, continúa el mismo regalo y Datil lo cobra una sola vez.
- Si tu saldo y tu línea de crédito no cubren el regalo, el SDK le dice al cliente que el regalo no está disponible por ahora y lo guarda. La próxima vez que muestres la vista, lo intenta de nuevo.

## Revisión y declaración

Datil revisa algunas solicitudes antes de emitir. Un cliente de 65 años o más siempre pasa por revisión, y una alerta de fraude también la activa.

Algunas solicitudes piden además una declaración breve: el cliente lee una frase frente a la cámara frontal, hasta 20 segundos. Datil la pide a un cliente de 65 años o más, cuando la prueba de vida queda cerca del límite, después de varios intentos, en un dispositivo compartido o cuando tu portal la exige en todas las ventas.

Mientras la revisión está abierta, el SDK muestra una pantalla de espera y consulta cada diez segundos. Si el cliente cierra la app, Datil le escribe con la decisión. Si la solicitud se aprueba, el correo le pide volver a tu app, y al abrir de nuevo `CertificateFlowView` el cliente sigue donde se quedó. Si se rechaza, el SDK muestra la pantalla de rechazo y la venta termina.

## Pruebas

Una clave de pruebas recorre las mismas pantallas y pasos que producción. Datil no factura, no cobra los regalos a tu saldo, no envía SMS, no consulta el Registro Civil y su CA no emite nada. El certificado se crea en el teléfono y vale un día.

Una venta de pruebas acepta solo las cédulas de prueba. Cada una lleva a un resultado fijo, así ves cada pantalla que tus clientes pueden encontrar:

| Cédula | Resultado |
| --- | --- |
| `0000000001` | Pasa todos los pasos |
| `0000000002` | El Registro Civil rechaza el código dactilar |
| `0000000003` | La primera comparación facial no coincide; la siguiente pasa |
| `0000000004` | Pide la declaración en voz alta |
| `0000000005` | Pasa a revisión y se aprueba al minuto. El correo pide al cliente volver a tu app |
| `0000000006` | Pasa a revisión y se rechaza al minuto |

En una venta de pruebas:

- el código del celular siempre es `000000`, y la pantalla lo muestra;
- cualquier código dactilar de seis a diez letras y números pasa, salvo con `0000000002`;
- la cámara hace una prueba de vida real, así que el rostro debe ser una persona frente al teléfono. Datil no lo compara con ninguna foto y no guarda la imagen;
- el video de la declaración se revisa y se descarta.

La prueba de vida y la declaración necesitan un iPhone físico. En el simulador, la venta de pruebas llega hasta la prueba de vida.

La app de ejemplo del SDK (`Example/CertificateSample.xcodeproj`) se comporta como la app de un socio. En un iPhone físico, primero elige tu equipo en Signing & Capabilities. Toca el botón de ajustes: muestra el bundle ID y el Team ID del ejemplo, cada uno con un botón para copiar. Regístralos como app de pruebas en tu portal y permite obsequios si quieres probar regalos. Después escribe la clave de pruebas y el slug del socio, elige una cédula de prueba y escribe un correo; el ejemplo los guarda. En el inicio, toca **Comprar firma electrónica** o **Recibe tu firma de regalo**. Su `collect` devuelve un ID nuevo sin cobrar.

Al terminar una venta de pruebas, el SDK crea localmente el archivo `Datil-PRUEBA.p12` (válido por un día y sin validez legal), verifica la copia guardada en Archivos e invoca `onFinished` con `CertificateOutcome(reference: <id>, saved: true)`.

### Pruebas vs. producción

El SDK detecta el ambiente por el prefijo de la clave (`dtl_pk_test_` o `dtl_pk_live_`), pero pasar a producción requiere registrar la app en ese ambiente y compilar para producción:

| Aspecto | Pruebas (`dtl_pk_test_…`) | Producción (`dtl_pk_live_…`) |
| --- | --- | --- |
| Portal (`partnerSlug`) | `https://<slug>.datil.id` | El mismo `https://<slug>.datil.id` |
| Registro en **Aplicaciones** | Una app en ambiente **Pruebas** (habilitar **Obsequios** si pruebas regalos) | Una app aparte en ambiente **Producción** (habilitar **Obsequios** si usarás regalos) |
| Entitlement de App Attest | Acepta `development` y `production` | Exige `com.apple.developer.devicecheck.appattest-environment` en `production` (TestFlight / App Store) |
| Dispositivo | Simulador hasta antes de prueba de vida; iPhone físico para flujo completo | Solo iPhone físico |
| Cédulas | Solo cédulas de prueba (`0000000001`–`0000000006`) | Cédulas reales ecuatorianas |
| Facturación, cupo y saldo | No factura ni descuenta cupo o saldo | Factura y descuenta del cupo de recaudo (venta) o saldo/línea de crédito (regalo) |
| Certificado emitido | Autofirmado local (`Datil-PRUEBA.p12`), válido 1 día, sin validez legal | Emitido por la CA de Datil |

## Liquidación

Datil asigna un cupo de recaudo a tu empresa. Cada venta de producción descuenta su total del cupo. Los regalos no usan el cupo: Datil los cobra a tu saldo cuando el cliente empieza la verificación. Tu empresa deposita lo recaudado y Datil asocia cada depósito con los IDs de transacción que cubre; un depósito puede cubrir muchas ventas.

## Errores que ve el cliente

| Mensaje | Causa |
| --- | --- |
| Este dispositivo no puede verificar la app. | Una clave de producción en un simulador o en una compilación de desarrollo |
| Este pago ya se usó para otra solicitud. | `collect` devolvió un ID que ya se usó con otro producto u otra persona |
| En pruebas usa una cédula de prueba, como 0000000001. | Una clave de pruebas con una cédula real |
| Tu pago está registrado. Intenta de nuevo para continuar con tu certificado. | Falla de red o rechazo del servidor al abrir la venta (`/sdk/v1/devices` o `/sdk/v1/sales`). Reintentar no vuelve a cobrar. |
| Esta app todavía no puede regalar certificados. | Un regalo desde una app sin obsequios permitidos |
| Tu certificado de regalo no está disponible en este momento. Intenta de nuevo más tarde. | Tu saldo y tu línea de crédito no cubren el regalo |
| No hay certificados disponibles en este momento. | El portal no tiene productos de persona natural activos |

### Diagnóstico de «No pudimos continuar»

La pantalla **No pudimos continuar** aparece en dos puntos de `CertificateFlowView`: al cargar el catálogo (`GET /sdk/v1/challenge` y `GET /sdk/v1/products`) o al abrir la venta (`POST /sdk/v1/devices` y `POST /sdk/v1/sales`).

Cuando el subtítulo es genérico (*Revisa tu conexión e intenta de nuevo.* o *Tu pago está registrado…*), los códigos más frecuentes del servidor son:

| Respuesta HTTP | Error JSON | Causa habitual |
| --- | --- | --- |
| `401` | `unknown_app` | Clave publicable o `partnerSlug` incorrectos, con espacios o de una app inactiva |
| `422` | `attestation_refused` | Team ID o Bundle ID distintos a los registrados, falta la capability App Attest, o clave `live` en compilación de desarrollo |
| `403` | `device_proof_refused` | Falla al validar la firma del dispositivo o restricción en la credencial/cupo de la app |

Para inspeccionar la respuesta exacta durante el desarrollo:

- En la consola de Xcode, filtra por el subsistema `com.datil.certificates`: el SDK registra el endpoint, el código HTTP y el error devuelto por el servidor (`unknown_app`, `attestation_refused`, `device_proof_refused`, etc.), o cualquier error de App Attest o red. También puedes inspeccionar las llamadas a `https://<slug>.datil.id/sdk/v1/*` con un proxy HTTP.
- El SDK guarda en `UserDefaults` la venta pendiente (`com.datil.certificates.pending.<clave>`) y la llave de App Attest (`com.datil.certificates.attest.<clave>`). Si cambias el Team ID, el Bundle ID o quieres descartar una venta de prueba interrumpida, reinstala la app o limpia esas claves.

Si necesitas ayuda de soporte de Datil para revisar un rechazo, envía:

1. Captura de pantalla con el subtítulo exacto y en qué momento apareció (al cargar productos o tras tocar **Pagar** / **Recibir mi certificado**).
2. `partnerSlug` y nombre de la app registrada (o prefijo y últimos seis caracteres de la clave publicable).
3. Team ID y Bundle ID exactos de la compilación.
4. Si corriste en iPhone físico o simulador, y tipo de compilación (Xcode Debug, TestFlight o App Store).
5. Hora aproximada del intento (con zona horaria).
