public enum Earcon: Equatable, Sendable {
    case listen, sent, error
}

public enum Speakable: Equatable, Sendable {
    case reply(String)
    case prompt(PermissionRequest)
    case notice(String)
}

public enum Mode: Equatable, Sendable {
    case off
    case idle
    case listening(verdictFor: PermissionRequest?, attempt: Int)
    case speaking(Speakable)
}

public struct AssistantState: Equatable, Sendable {
    public var mode: Mode
    public var queue: [Speakable]
    public var pending: [PermissionRequest]
    public var relistenFor: PermissionRequest?

    public init() {
        mode = .off
        queue = []
        pending = []
        relistenFor = nil
    }
}

public enum AssistantEvent: Equatable, Sendable {
    case enabled(Bool)
    case trigger
    /// Final transcript. Empty means nothing was heard.
    case transcript(String)
    case reply(String)
    case notice(String)
    case permission(PermissionRequest)
    case speechFinished
    case resolvedElsewhere(String)
}

public enum AssistantEffect: Equatable, Sendable {
    case startListening
    case finishListening
    case stopListening
    case send(String)
    case sendVerdict(id: String, allow: Bool)
    case speak(String)
    case stopSpeaking
    case earcon(Earcon)
}

private let approveOrDeny = "Say approve or deny."

/// Pure state machine for the glasses voice loop. The caller performs the returned effects.
public func reduce(_ state: inout AssistantState, _ event: AssistantEvent) -> [AssistantEffect] {
    switch event {
    case .enabled(let on):
        return setEnabled(&state, on)
    case .trigger:
        return trigger(&state)
    case .transcript(let text):
        return heard(&state, text)
    case .reply(let text):
        return deliver(&state, .reply(text))
    case .notice(let text):
        return notice(&state, text)
    case .permission(let request):
        return permission(&state, request)
    case .speechFinished:
        return speechFinished(&state)
    case .resolvedElsewhere(let id):
        return resolvedElsewhere(&state, id)
    }
}

private func setEnabled(_ state: inout AssistantState, _ on: Bool) -> [AssistantEffect] {
    if on {
        if state.mode == .off { state.mode = .idle }
        return []
    }
    state.mode = .off
    state.queue = []
    state.relistenFor = nil
    return [.stopListening, .stopSpeaking]
}

private func trigger(_ state: inout AssistantState) -> [AssistantEffect] {
    switch state.mode {
    case .idle:
        state.mode = .listening(verdictFor: nil, attempt: 0)
        return [.earcon(.listen), .startListening]
    case .speaking(.prompt(let request)):
        state.mode = .listening(verdictFor: request, attempt: 0)
        return [.stopSpeaking, .earcon(.listen), .startListening]
    case .speaking:
        state.mode = .listening(verdictFor: nil, attempt: 0)
        return [.stopSpeaking, .earcon(.listen), .startListening]
    case .listening:
        return [.finishListening]
    case .off:
        return []
    }
}

private func heard(_ state: inout AssistantState, _ text: String) -> [AssistantEffect] {
    guard case .listening(let request, let attempt) = state.mode else { return [] }
    guard let request else {
        if text.isEmpty { return [.earcon(.error)] + advance(&state) }
        return [.send(text), .earcon(.sent)] + advance(&state)
    }
    let verdict = parseVerdict(text)
    switch verdict {
    case .allow, .deny:
        state.pending.removeAll { $0.requestId == request.requestId }
        return [.sendVerdict(id: request.requestId, allow: verdict == .allow)] + advance(&state)
    case .unknown where attempt == 0:
        state.relistenFor = request
        state.mode = .speaking(.notice(approveOrDeny))
        return [.speak(approveOrDeny)]
    case .unknown:
        return advance(&state)
    }
}

private func deliver(_ state: inout AssistantState, _ item: Speakable) -> [AssistantEffect] {
    guard state.mode == .idle else {
        state.queue.append(item)
        return []
    }
    state.mode = .speaking(item)
    return [.speak(text(of: item))]
}

private func notice(_ state: inout AssistantState, _ text: String) -> [AssistantEffect] {
    guard state.mode != .off else { return [] }
    return deliver(&state, .notice(text))
}

private func permission(_ state: inout AssistantState, _ request: PermissionRequest) -> [AssistantEffect] {
    state.pending.append(request)
    guard state.mode == .idle else {
        // Prompts go ahead of replies but keep their own arrival order.
        let index = state.queue.firstIndex { item in
            if case .prompt = item { return false }
            return true
        } ?? state.queue.count
        state.queue.insert(.prompt(request), at: index)
        return []
    }
    state.mode = .speaking(.prompt(request))
    return [.speak(spokenPrompt(request))]
}

private func speechFinished(_ state: inout AssistantState) -> [AssistantEffect] {
    guard case .speaking(let current) = state.mode else { return [] }
    switch current {
    case .prompt(let request):
        state.mode = .listening(verdictFor: request, attempt: 0)
        return [.earcon(.listen), .startListening]
    case .notice:
        guard let request = state.relistenFor else { return advance(&state) }
        state.relistenFor = nil
        state.mode = .listening(verdictFor: request, attempt: 1)
        return [.earcon(.listen), .startListening]
    case .reply:
        return advance(&state)
    }
}

private func resolvedElsewhere(_ state: inout AssistantState, _ id: String) -> [AssistantEffect] {
    state.pending.removeAll { $0.requestId == id }
    state.queue.removeAll { item in
        if case .prompt(let request) = item { return request.requestId == id }
        return false
    }
    if state.relistenFor?.requestId == id { state.relistenFor = nil }

    switch state.mode {
    case .listening(let request?, _) where request.requestId == id:
        return [.stopListening] + advance(&state)
    case .speaking(.prompt(let request)) where request.requestId == id:
        return [.stopSpeaking] + advance(&state)
    default:
        return []
    }
}

/// Speaks the next queued item, or goes idle when the queue is empty.
private func advance(_ state: inout AssistantState) -> [AssistantEffect] {
    guard !state.queue.isEmpty else {
        state.mode = .idle
        return []
    }
    let next = state.queue.removeFirst()
    state.mode = .speaking(next)
    return [.speak(text(of: next))]
}

private func text(of item: Speakable) -> String {
    switch item {
    case .reply(let text), .notice(let text): speakable(text)
    case .prompt(let request): spokenPrompt(request)
    }
}
