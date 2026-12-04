import Testing
@testable import GlassBridgeKit

private func run(_ state: inout AssistantState, _ events: [AssistantEvent]) -> [AssistantEffect] {
    events.flatMap { reduce(&state, $0) }
}

private func idleState() -> AssistantState {
    var state = AssistantState()
    _ = reduce(&state, .enabled(true))
    return state
}

private let prompt = sampleRequest("abcde")

@Suite struct AssistantTests {
    @Test func enablingFromOffGoesIdle() {
        var state = AssistantState()
        #expect(reduce(&state, .enabled(true)).isEmpty)
        #expect(state.mode == .idle)
    }

    @Test func disablingStopsAndEmptiesQueue() {
        var state = idleState()
        _ = run(&state, [.reply("first"), .reply("second")])
        _ = run(&state, [.enabled(false)])
        #expect(state.mode == .off)
        #expect(state.queue.isEmpty)
    }

    @Test func triggerWhileIdleListens() {
        var state = idleState()
        #expect(reduce(&state, .trigger) == [.earcon(.listen), .startListening])
        #expect(state.mode == .listening(verdictFor: nil, attempt: 0))
    }

    @Test func triggerDuringPromptListensForVerdict() {
        var state = idleState()
        _ = run(&state, [.permission(prompt)])
        #expect(state.mode == .speaking(.prompt(prompt)))
        #expect(reduce(&state, .trigger) == [.stopSpeaking, .earcon(.listen), .startListening])
        #expect(state.mode == .listening(verdictFor: prompt, attempt: 0))
    }

    @Test func triggerDuringReplyDropsItAndListens() {
        var state = idleState()
        _ = run(&state, [.reply("long answer")])
        #expect(reduce(&state, .trigger) == [.stopSpeaking, .earcon(.listen), .startListening])
        #expect(state.mode == .listening(verdictFor: nil, attempt: 0))
    }

    @Test func triggerWhileListeningFinishes() {
        var state = idleState()
        _ = reduce(&state, .trigger)
        #expect(reduce(&state, .trigger) == [.finishListening])
    }

    @Test func emptyTranscriptPlaysErrorAndGoesIdle() {
        var state = idleState()
        _ = reduce(&state, .trigger)
        #expect(reduce(&state, .transcript("")) == [.earcon(.error)])
        #expect(state.mode == .idle)
    }

    @Test func transcriptWhileListeningSendsUtterance() {
        var state = idleState()
        _ = reduce(&state, .trigger)
        #expect(reduce(&state, .transcript("approve")) == [.send("approve"), .earcon(.sent)])
    }

    @Test func allowVerdictSendsAndClearsPending() {
        var state = idleState()
        _ = run(&state, [.permission(prompt), .speechFinished, .transcript("approve")])
        #expect(state.pending.isEmpty)
        #expect(state.mode == .idle)
    }

    @Test func verdictEffectCarriesRequestID() {
        var state = idleState()
        let effects = run(&state, [.permission(prompt), .speechFinished])
        #expect(effects == [.speak(spokenPrompt(prompt)), .earcon(.listen), .startListening])
        #expect(reduce(&state, .transcript("deny it")) == [.sendVerdict(id: "abcde", allow: false)])
    }

    @Test func unknownVerdictAsksOnceMoreThenStopsRetrying() {
        var state = idleState()
        _ = run(&state, [.permission(prompt), .speechFinished])
        #expect(reduce(&state, .transcript("what?")) == [.speak("Say approve or deny.")])
        #expect(state.mode == .speaking(.notice("Say approve or deny.")))
        #expect(reduce(&state, .speechFinished) == [.earcon(.listen), .startListening])
        #expect(state.mode == .listening(verdictFor: prompt, attempt: 1))
        _ = reduce(&state, .transcript("what?"))
        #expect(state.mode == .idle)
        #expect(state.pending == [prompt])
    }

    @Test func replyWhileIdleSpeaksImmediately() {
        var state = idleState()
        #expect(reduce(&state, .reply("Hello")) == [.speak("Hello")])
        #expect(state.mode == .speaking(.reply("Hello")))
    }

    @Test func replyWhileSpeakingIsQueued() {
        var state = idleState()
        _ = run(&state, [.reply("first"), .reply("second")])
        #expect(state.queue == [.reply("second")])
    }

    @Test func permissionWhileIdleSpeaksPrompt() {
        var state = idleState()
        #expect(reduce(&state, .permission(prompt)) == [.speak(spokenPrompt(prompt))])
        #expect(state.mode == .speaking(.prompt(prompt)))
        #expect(state.pending == [prompt])
    }

    @Test func permissionQueuesAheadOfReplies() {
        var state = idleState()
        _ = run(&state, [.reply("first"), .reply("queued reply")])
        _ = reduce(&state, .permission(prompt))
        #expect(state.queue == [.prompt(prompt), .reply("queued reply")])
    }

    @Test func speechFinishedAfterPromptListens() {
        var state = idleState()
        _ = run(&state, [.permission(prompt)])
        #expect(reduce(&state, .speechFinished) == [.earcon(.listen), .startListening])
        #expect(state.mode == .listening(verdictFor: prompt, attempt: 0))
    }

    @Test func speechFinishedAdvancesQueue() {
        var state = idleState()
        _ = run(&state, [.reply("first"), .reply("second")])
        #expect(reduce(&state, .speechFinished) == [.speak("second")])
        #expect(state.mode == .speaking(.reply("second")))
    }

    @Test func transcriptAfterPromptSpeechSendsVerdict() {
        var state = idleState()
        _ = run(&state, [.permission(prompt), .speechFinished])
        #expect(reduce(&state, .transcript("approve")) == [.sendVerdict(id: "abcde", allow: true)])
    }

    @Test func resolvedElsewhereStopsListeningForThatPrompt() {
        var state = idleState()
        _ = run(&state, [.permission(prompt), .speechFinished])
        #expect(reduce(&state, .resolvedElsewhere("abcde")) == [.stopListening])
        #expect(state.mode == .idle)
        #expect(state.pending.isEmpty)
    }

    @Test func resolvedElsewhereStopsSpokenPrompt() {
        var state = idleState()
        _ = run(&state, [.permission(prompt)])
        #expect(reduce(&state, .resolvedElsewhere("abcde")) == [.stopSpeaking])
        #expect(state.mode == .idle)
    }

    @Test func noticeWhileIdleSpeaksAtOnce() {
        var state = idleState()
        #expect(reduce(&state, .notice("Paused")) == [.speak(speakable("Paused"))])
        #expect(state.mode == .speaking(.notice("Paused")))
    }

    @Test func noticeWaitsForCurrentSpeech() {
        var state = idleState()
        _ = run(&state, [.reply("Hello")])
        #expect(reduce(&state, .notice("Paused")).isEmpty)
        #expect(state.queue == [.notice("Paused")])
        #expect(reduce(&state, .speechFinished) == [.speak(speakable("Paused"))])
    }

    @Test func noticeWhileOffIsDropped() {
        var state = AssistantState()
        #expect(reduce(&state, .notice("Paused")).isEmpty)
        #expect(state.queue.isEmpty)
    }
}
