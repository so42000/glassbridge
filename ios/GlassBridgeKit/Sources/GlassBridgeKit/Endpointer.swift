/// Decides when a spoken utterance is over: silence after the last partial, or a hard cap.
public struct Endpointer: Sendable {
    public var silenceTimeout: Double = 1.2
    public var maxDuration: Double = 30.0
    private var startedAt: Double = 0
    private var lastPartialAt: Double?

    public init() {}

    public mutating func start(at time: Double) {
        startedAt = time
        lastPartialAt = nil
    }

    public mutating func partial(at time: Double) {
        lastPartialAt = time
    }

    /// Without any partial, only the hard cap applies: silence is measured from the last partial.
    public func shouldEnd(at time: Double) -> Bool {
        if time - startedAt > maxDuration { return true }
        guard let lastPartialAt else { return false }
        return time - lastPartialAt > silenceTimeout
    }
}
