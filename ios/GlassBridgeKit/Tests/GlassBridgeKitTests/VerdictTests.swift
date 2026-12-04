import Testing
@testable import GlassBridgeKit

@Suite struct VerdictTests {
    @Test(arguments: ["Approve.", "yes please", "Yes, approve it", "yep"])
    func approvingWordsAllow(_ text: String) {
        #expect(parseVerdict(text) == .allow)
    }

    @Test(arguments: ["deny it", "No", "don’t", "Cancel that"])
    func denyingWordsDeny(_ text: String) {
        #expect(parseVerdict(text) == .deny)
    }

    /// "ok" and "reject" are not on the plan's word lists, so they never approve or deny a prompt.
    @Test(arguments: ["yes no", "what?", "", "approve or deny", "ok", "reject that"])
    func ambiguousOrUnlistedIsUnknown(_ text: String) {
        #expect(parseVerdict(text) == .unknown)
    }
}
