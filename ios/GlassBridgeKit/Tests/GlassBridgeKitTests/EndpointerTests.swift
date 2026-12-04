import Testing
@testable import GlassBridgeKit

@Suite struct EndpointerTests {
    @Test func endsAfterSilenceFollowingPartial() {
        var endpointer = Endpointer()
        endpointer.start(at: 0)
        endpointer.partial(at: 1.1)
        #expect(endpointer.shouldEnd(at: 2.2) == false)
        #expect(endpointer.shouldEnd(at: 2.31) == true)
    }

    @Test func withoutPartialsOnlyMaxDurationEnds() {
        var endpointer = Endpointer()
        endpointer.start(at: 0)
        #expect(endpointer.shouldEnd(at: 5) == false)
        #expect(endpointer.shouldEnd(at: 30.01) == true)
    }
}
