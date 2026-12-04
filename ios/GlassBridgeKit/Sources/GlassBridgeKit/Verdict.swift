public enum Verdict: Equatable, Sendable {
    case allow
    case deny
    case unknown
}

private let allowWords: Set<String> = ["approve", "approved", "allow", "yes", "yeah", "yep", "sure"]
private let denyWords: Set<String> = ["deny", "denied", "no", "nope", "cancel", "stop", "don't", "dont"]

/// Reads a spoken answer to a permission prompt. Anything that names both sides, or neither, is unknown.
public func parseVerdict(_ text: String) -> Verdict {
    let words = text
        .lowercased()
        .replacing("’", with: "'")
        .split { !($0.isLetter || $0 == "'") }
        .map(String.init)
    let allow = words.contains { allowWords.contains($0) }
    let deny = words.contains { denyWords.contains($0) }
    switch (allow, deny) {
    case (true, false): return .allow
    case (false, true): return .deny
    default: return .unknown
    }
}
