import CryptoKit
import DeviceCheck
import Foundation

/// Body for `POST /v1/devices`: proof from App Attest that this is the real app on a real device.
struct DeviceRegistration: Encodable {
    let keyId: String
    let attestation: String
    let challenge: String
}

enum DeviceAttestation {
    /// False in the simulator, which registers without proof against a dev server with App Attest off.
    static var isSupported: Bool { DCAppAttestService.shared.isSupported }

    /// Makes a new App Attest key and has Apple attest it over the server's one-time challenge.
    static func register(challenge: String) async throws -> DeviceRegistration {
        let service = DCAppAttestService.shared
        let keyId = try await service.generateKey()
        let clientDataHash = Data(SHA256.hash(data: Data(challenge.utf8)))
        let attestation = try await service.attestKey(keyId, clientDataHash: clientDataHash)
        return DeviceRegistration(keyId: keyId, attestation: attestation.base64EncodedString(), challenge: challenge)
    }
}
