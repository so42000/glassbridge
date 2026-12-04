import Foundation
import Testing
@testable import GlassBridgeKit

private let fingerprint = String(repeating: "ab", count: 32)

private func uri(_ text: String) throws -> URL {
    try #require(URL(string: text))
}

@Suite struct PairingURITests {
    @Test func parsesHostPairingURI() throws {
        let info = try PairingInfo.parse(uri(
            "glassbridge://pair?v=1&a=192.168.1.10:47820,100.90.1.2:47820&fp=\(fingerprint)&c=ABCD2EFGHJ"
        ))
        #expect(info.addresses == ["192.168.1.10:47820", "100.90.1.2:47820"])
        #expect(info.fingerprint == fingerprint)
        #expect(info.code == "ABCD2EFGHJ")
    }

    @Test func rejectsShortFingerprint() throws {
        let short = String(repeating: "ab", count: 31) + "a"
        let url = try uri("glassbridge://pair?v=1&a=10.0.0.2:47820&fp=\(short)&c=ABCD2EFGHJ")
        #expect(throws: PairingError.self) { try PairingInfo.parse(url) }
    }

    @Test func rejectsMissingCode() throws {
        let url = try uri("glassbridge://pair?v=1&a=10.0.0.2:47820&fp=\(fingerprint)")
        #expect(throws: PairingError.self) { try PairingInfo.parse(url) }
    }

    @Test func rejectsWrongScheme() throws {
        let url = try uri("http://pair?v=1&a=10.0.0.2:47820&fp=\(fingerprint)&c=ABCD2EFGHJ")
        #expect(throws: PairingError.self) { try PairingInfo.parse(url) }
    }
}
