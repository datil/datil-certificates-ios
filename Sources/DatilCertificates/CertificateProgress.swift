import Foundation

/// Decode the status fields forwarded by the partner's backend when the app becomes active.
public struct CertificateProgress: Decodable {
    public enum Step: Equatable {
        case verification, awaitingFileConfirmation, complete, sandboxComplete, cancelled, callbackFailed
        case unknown(String)
    }

    public let referenceID: String
    public let step: Step

    private enum CodingKeys: String, CodingKey {
        case referenceID = "reference_id", status, holderDelivery = "holder_delivery"
    }

    private struct Delivery: Decodable { let status: String }

    public init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        referenceID = try fields.decode(String.self, forKey: .referenceID)
        let status = try fields.decode(String.self, forKey: .status)
        let delivery = try fields.decodeIfPresent(Delivery.self, forKey: .holderDelivery)
        if delivery?.status == "confirmed" {
            step = .complete
            return
        }
        if delivery?.status == "awaiting_file_confirmation" {
            step = .awaitingFileConfirmation
            return
        }
        switch status {
        case "pending", "opened": step = .verification
        case "issued": step = .awaitingFileConfirmation
        case "test_completed": step = .sandboxComplete
        case "cancelled": step = .cancelled
        case "failed": step = .callbackFailed
        default: step = .unknown(status)
        }
    }
}
