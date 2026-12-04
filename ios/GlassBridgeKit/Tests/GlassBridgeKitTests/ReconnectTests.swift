import Testing
@testable import GlassBridgeKit

@Suite struct ReconnectPolicyTests {
    @Test func backoffDoublesThenCapsAtThirtySeconds() {
        let delays = (0...6).map { ReconnectPolicy.delay(afterFailures: $0) }
        #expect(delays == [1, 2, 4, 8, 16, 30, 30])
    }

    @Test func lastGoodAddressTriesFirst() {
        #expect(ReconnectPolicy.addressOrder(["a:1", "b:2"], preferring: "b:2") == ["b:2", "a:1"])
    }

    @Test func unknownOrMissingPreferenceKeepsPairingOrder() {
        #expect(ReconnectPolicy.addressOrder(["a:1", "b:2"], preferring: "c:3") == ["a:1", "b:2"])
        #expect(ReconnectPolicy.addressOrder(["a:1", "b:2"], preferring: nil) == ["a:1", "b:2"])
    }
}
