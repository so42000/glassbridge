import Testing
@testable import GlassBridgeKit

@Suite struct VerdictTests {
    @Test(arguments: ["Approve.", "yes please", "Yes, approve it", "ok"])
    func approvingWordsAllow(_ text: String) {
        #expect(parseVerdict(text) == .allow)
    }

    @Test(arguments: ["deny it", "No", "don’t", "Reject that"])
    func denyingWordsDeny(_ text: String) {
        #expect(parseVerdict(text) == .deny)
    }

    @Test(arguments: ["yes no", "what?", "", "approve or deny"])
    func ambiguousOrEmptyIsUnknown(_ text: String) {
        #expect(parseVerdict(text) == .unknown)
    }
}
