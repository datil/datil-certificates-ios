import Foundation
import CryptoKit

/// Only the offline demo installs this transport. Its host cannot resolve on the internet.
final class SampleProtocol: URLProtocol {
    private static let order = "d60d4946-403c-4693-aa71-55183f7e4223"
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url, url.host == "sample.invalid" else {
            client?.urlProtocol(self, didFailWithError: URLError(.unsupportedURL))
            return
        }
        let base = "/certificate-requests/orders/" + Self.order
        let response: [String: Any]
        switch (request.httpMethod, url.path) {
        case ("GET", "/certificate-requests/example"):
            response = ["order": Self.order, "csrf": "offline"]
        case ("GET", base + "/consent"):
            response = ["accepted": false,
                        "data": document("Tratamiento de datos", "En la demostración puedes revisar y aceptar dos textos de ejemplo."),
                        "contract": document("Servicio de certificación", "Esta muestra permite practicar la entrega de un archivo de prueba.")]
        case ("POST", base + "/consent"):
            response = ["accepted": true]
        case ("GET", base + "/delivery"):
            response = ["statements": [
                ["key": "sample", "text": "Entiendo que el archivo es una muestra."],
                ["key": "copy", "text": "Seleccionaré la copia que guardé para comprobarla."]
            ]]
        case ("POST", base + "/delivery"):
            response = ["delivered": true]
        default:
            client?.urlProtocol(self, didFailWithError: URLError(.resourceUnavailable))
            return
        }
        do {
            let data = try JSONSerialization.data(withJSONObject: response)
            let http = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil,
                                       headerFields: ["Content-Type": "application/json"])!
            client?.urlProtocol(self, didReceive: http, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch { client?.urlProtocol(self, didFailWithError: error) }
    }

    override func stopLoading() {}

    private func document(_ title: String, _ text: String) -> [String: String] {
        let hash = SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
        return ["title": title, "text": text, "sha256": hash, "version": "demo"]
    }
}
