import Foundation
import GlassBridgeKit

enum PairingFailure: Error, Equatable {
    case badCode
    case expired
    case locked
    case unexpectedResponse
    case unreachable

    /// The server rejected the pairing itself; other addresses would get the same answer.
    var isDefinitive: Bool {
        switch self {
        case .badCode, .expired, .locked: true
        case .unexpectedResponse, .unreachable: false
        }
    }

    var message: String {
        switch self {
        case .badCode: "Wrong pairing code. Run pair on the computer for a new link."
        case .expired: "This pairing link expired. Run pair on the computer again."
        case .locked: "Too many attempts. Wait a few minutes, then run pair again."
        case .unexpectedResponse: "The computer sent an unexpected reply."
        case .unreachable: "Could not reach the computer at any listed address."
        }
    }
}

enum PairingClient {
    /// Tries each address in order; a server rejection stops immediately.
    static func pair(_ info: PairingInfo, deviceName: String) async throws -> PairedHost {
        for address in info.addresses {
            do {
                return try await pair(at: address, info: info, deviceName: deviceName)
            } catch let failure as PairingFailure where failure.isDefinitive {
                throw failure
            } catch {
                continue
            }
        }
        throw PairingFailure.unreachable
    }

    private static func pair(at address: String, info: PairingInfo, deviceName: String) async throws -> PairedHost {
        guard let url = URL(string: "https://\(address)/v1/pair") else {
            throw PairingFailure.unreachable
        }
        var request = URLRequest(url: url, timeoutInterval: 5)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(
            PairRequest(code: info.code, deviceName: String(deviceName.prefix(64)))
        )
        let session = URLSession(
            configuration: .ephemeral,
            delegate: PinnedSessionDelegate(fingerprint: info.fingerprint),
            delegateQueue: nil
        )
        defer { session.finishTasksAndInvalidate() }
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw PairingFailure.unexpectedResponse
        }
        switch http.statusCode {
        case 200:
            guard let body = try? JSONDecoder().decode(PairResponse.self, from: data) else {
                throw PairingFailure.unexpectedResponse
            }
            return PairedHost(
                deviceId: body.deviceId,
                token: body.token,
                fingerprint: info.fingerprint,
                addresses: info.addresses,
                computerName: nil
            )
        case 403: throw PairingFailure.badCode
        case 410: throw PairingFailure.expired
        case 423: throw PairingFailure.locked
        default: throw PairingFailure.unexpectedResponse
        }
    }
}

private struct PairRequest: Encodable {
    let code: String
    let deviceName: String

    enum CodingKeys: String, CodingKey {
        case code
        case deviceName = "device_name"
    }
}

private struct PairResponse: Decodable {
    let deviceId: String
    let token: String

    enum CodingKeys: String, CodingKey {
        case deviceId = "device_id"
        case token
    }
}
