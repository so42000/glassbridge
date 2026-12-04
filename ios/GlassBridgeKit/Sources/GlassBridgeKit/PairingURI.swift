import Foundation

public enum PairingError: Error, Equatable {
    case notAPairingURI
    case unsupportedVersion
    case noAddress
    case badFingerprint
    case missingCode
}

/// Parsed `glassbridge://pair?v=1&a=<host:port>[,...]&fp=<sha256 hex>&c=<code>` from the PC.
public struct PairingInfo: Equatable, Sendable {
    public let addresses: [String]
    public let fingerprint: String
    public let code: String

    public static func parse(_ url: URL) throws(PairingError) -> PairingInfo {
        guard url.scheme == "glassbridge", url.host == "pair" else { throw .notAPairingURI }
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? {
            items.first { $0.name == name }?.value
        }
        guard value("v") == "1" else { throw .unsupportedVersion }

        let addresses = (value("a") ?? "")
            .split(separator: ",")
            .map(String.init)
            .filter { !$0.isEmpty }
        guard !addresses.isEmpty else { throw .noAddress }

        let fingerprint = value("fp") ?? ""
        guard fingerprint.count == 64, fingerprint.allSatisfy(\.isHexDigit) else { throw .badFingerprint }

        guard let code = value("c"), !code.isEmpty else { throw .missingCode }
        return PairingInfo(addresses: addresses, fingerprint: fingerprint.lowercased(), code: code)
    }
}
