import Foundation
import Testing
@testable import GlassBridgeKit

@Suite struct EarconTests {
    @Test func sineWAVHasRiffHeaderAndExpectedLength() {
        let wav = sineWAV(frequency: 880, durationMs: 120)
        #expect(String(decoding: wav.prefix(4), as: UTF8.self) == "RIFF")
        #expect(wav.count == 44 + 16000 * 120 / 1000 * 2)
    }
}
