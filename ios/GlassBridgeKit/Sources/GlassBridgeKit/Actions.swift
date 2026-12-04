import Foundation

public enum ActionError: Error, Equatable {
    case unknownAction(String)
    case invalid(String)
}

public enum MusicCommand: String, Equatable, Sendable {
    case play, pause, next, previous
}

/// A validated phone action, ready to run through iOS.
public enum PhoneCommand: Equatable, Sendable {
    case openURL(URL)
    case call(URL)
    case sms(recipient: String, body: String)
    case navigate(URL)
    case alarm(hour: Int, minute: Int, label: String?)
    case timer(seconds: Int, label: String?)
    case music(MusicCommand)
    case flashlight(Bool)
}

private let blockedSchemes: Set<String> = ["javascript", "file", "data", "about", "blob"]

/// Validates a phone action with the same rules as the host's phone tool schemas.
public func decodeAction(_ action: PhoneAction) throws(ActionError) -> PhoneCommand {
    let args = action.args
    switch action.name {
    case "open_url":
        let raw = try string("url", args, max: 2000)
        guard let url = URL(string: raw), let scheme = url.scheme?.lowercased(), !blockedSchemes.contains(scheme) else {
            throw .invalid("url")
        }
        return .openURL(url)
    case "call":
        return .call(try telURL(try string("number", args, max: 50)))
    case "send_sms":
        let recipient = try normalizedNumber(try string("to", args, max: 50))
        let body = try string("body", args, max: 1000)
        return .sms(recipient: recipient, body: body)
    case "navigate":
        let destination = try string("destination", args, max: 200)
        let mode = try optionalString("mode", args) ?? "driving"
        let flag: String
        switch mode {
        case "driving": flag = "d"
        case "walking": flag = "w"
        case "transit": flag = "r"
        default: throw .invalid("mode")
        }
        let encoded = destination.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
        return .navigate(URL(string: "maps://?daddr=\(encoded)&dirflg=\(flag)")!)
    case "set_alarm":
        let time = try string("time", args, max: 5)
        guard let match = time.firstMatch(of: /^([01]\d|2[0-3]):([0-5]\d)$/) else { throw .invalid("time") }
        return .alarm(hour: Int(match.1)!, minute: Int(match.2)!, label: try optionalString("label", args, max: 40))
    case "set_timer":
        let seconds = try integer("seconds", args, range: 1...86400)
        return .timer(seconds: seconds, label: try optionalString("label", args, max: 40))
    case "music":
        guard let command = MusicCommand(rawValue: try string("command", args, max: 20)) else {
            throw .invalid("command")
        }
        return .music(command)
    case "flashlight":
        guard case .bool(let on)? = args["on"] else { throw .invalid("on") }
        return .flashlight(on)
    default:
        throw .unknownAction(action.name)
    }
}

/// One line for the spoken-action notification, e.g. `call +15551234567`.
public func actionSummary(_ command: PhoneCommand) -> String {
    switch command {
    case .openURL(let url): "open \(url.absoluteString)"
    case .call(let url): "call \(url.absoluteString.dropFirst(4))"
    case .sms(let recipient, let body): "text \(recipient): \(body)"
    case .navigate: "navigate"
    case .alarm(let hour, let minute, _): String(format: "alarm %02d:%02d", hour, minute)
    case .timer(let seconds, _): "timer \(seconds) seconds"
    case .music(let command): "music \(command.rawValue)"
    case .flashlight(let on): on ? "flashlight on" : "flashlight off"
    }
}

private func string(_ key: String, _ args: [String: JSONValue], max: Int) throws(ActionError) -> String {
    guard case .string(let value)? = args[key], (1...max).contains(value.count) else { throw .invalid(key) }
    return value
}

private func optionalString(_ key: String, _ args: [String: JSONValue], max: Int? = nil) throws(ActionError) -> String? {
    guard let raw = args[key] else { return nil }
    guard case .string(let value) = raw else { throw .invalid(key) }
    if let max, value.count > max { throw .invalid(key) }
    return value
}

private func integer(_ key: String, _ args: [String: JSONValue], range: ClosedRange<Int>) throws(ActionError) -> Int {
    guard case .number(let value)? = args[key], value == value.rounded(), range.contains(Int(exactly: value) ?? -1) else {
        throw .invalid(key)
    }
    return Int(value)
}

private func normalizedNumber(_ raw: String) throws(ActionError) -> String {
    let stripped = raw.filter { !$0.isWhitespace && !"-().".contains($0) }
    guard stripped.firstMatch(of: /^\+?[0-9]{3,15}$/) != nil else { throw .invalid("number") }
    return stripped
}

private func telURL(_ raw: String) throws(ActionError) -> URL {
    URL(string: "tel:\(try normalizedNumber(raw))")!
}
