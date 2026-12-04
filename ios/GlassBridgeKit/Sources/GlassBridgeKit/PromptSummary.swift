import Foundation

private let maxSpokenField = 120

/// One spoken sentence that asks the user to approve or deny a Claude Code tool call.
public func spokenPrompt(_ request: PermissionRequest) -> String {
    "Claude wants to \(promptSummary(request)). Say approve or deny."
}

/// What the tool call will do, phrased to follow "Claude wants to". The notification body shows this too.
public func promptSummary(_ request: PermissionRequest) -> String {
    let tool = request.toolName.components(separatedBy: "__").last ?? request.toolName
    let preview = Preview(request.inputPreview)
    return knownSummary(tool, request, preview) ?? "use \(tool): \(clip(request.description))"
}

/// Nil when the tool has no dedicated wording, or when the fields it needs are unreadable.
private func knownSummary(_ tool: String, _ request: PermissionRequest, _ preview: Preview) -> String? {
    switch tool {
    case "phone_call":
        return preview.spoken("number").map { "call \($0)" }
    case "phone_send_sms":
        guard let to = preview.spoken("to") else { return nil }
        return "text \(to): \(preview.spoken("body") ?? "")"
    case "phone_open_url":
        return linkTarget(preview.value("url")).map { "open \($0)" }
    case "phone_navigate":
        return preview.spoken("destination").map { "start directions to \($0)" }
    case "phone_set_alarm":
        return preview.spoken("time").map { "set an alarm for \($0)" }
    case "phone_set_timer":
        return preview.integer("seconds").map { "set a timer for \(duration($0))" }
    case "phone_music":
        return preview.spoken("command").map { "\($0) Apple Music" }
    case "phone_flashlight":
        return preview.flag("on").map { $0 ? "turn the flashlight on" : "turn the flashlight off" }
    case "computer_media":
        return preview.spoken("command").map { command in "press \(command.replacing("_", with: " ")) on your computer" }
    case "computer_screenshot":
        return "take a screenshot of your computer"
    case "computer_lock":
        return "lock your computer"
    case "computer_open":
        return preview.spoken("target").map { "open \($0) on your computer" }
    case "Bash", "PowerShell":
        if request.description == "Run shell command", let command = preview.spoken("command") {
            return "run this command: \(command)"
        }
        return "run a command: \(clip(request.description))"
    case "Write", "Edit":
        return preview.value("file_path").map { "edit the file \(clip(lastComponent($0)))" }
    default:
        return nil
    }
}

/// The tool's `input_preview`: parsed as JSON, or scanned as raw text when it is not valid JSON.
private struct Preview {
    private let raw: String
    private let object: [String: Any]?

    init(_ raw: String) {
        self.raw = raw
        object = raw.data(using: .utf8).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
    }

    /// A string or number field, clipped for speech.
    func spoken(_ key: String) -> String? {
        value(key).map(clip)
    }

    /// A string or number field, unclipped.
    func value(_ key: String) -> String? {
        guard let object else { return scanned(key) }
        if let text = object[key] as? String { return text }
        return (object[key] as? NSNumber)?.stringValue
    }

    func integer(_ key: String) -> Int? {
        guard let object else { return value(key).flatMap { Int($0) } }
        return (object[key] as? NSNumber)?.intValue
    }

    func flag(_ key: String) -> Bool? {
        guard let object else { return nil }
        return object[key] as? Bool
    }

    /// Finds `"key": "text"` or `"key": 123` in a preview that is not valid JSON.
    private func scanned(_ key: String) -> String? {
        guard let keyRange = raw.range(of: "\"\(key)\"") else { return nil }
        let rest = raw[keyRange.upperBound...].drop(while: { $0 == " " })
        guard rest.first == ":" else { return nil }
        let remainder = rest.dropFirst().drop(while: { $0 == " " })
        if remainder.first == "\"" {
            return quotedText(remainder.dropFirst())
        }
        let digits = remainder.prefix(while: { $0.isNumber })
        return digits.isEmpty ? nil : String(digits)
    }
}

/// Text up to the closing quote, or to the end of a preview that stops early.
private func quotedText(_ body: Substring) -> String {
    var result = ""
    var escaped = false
    for character in body {
        if escaped {
            result.append(character)
            escaped = false
        } else if character == "\\" {
            escaped = true
        } else if character == "\"" {
            break
        } else {
            result.append(character)
        }
    }
    return result
}

/// The host, or the scheme when there is no host. Nil when the link does not parse.
private func linkTarget(_ raw: String?) -> String? {
    guard let raw, let url = URL(string: raw), let target = url.host ?? url.scheme else { return nil }
    return clip(target)
}

private func lastComponent(_ path: String) -> String {
    path.split { $0 == "/" || $0 == "\\" }.last.map(String.init) ?? path
}

private func clip(_ text: String) -> String {
    guard text.count > maxSpokenField else { return text }
    return String(text.prefix(maxSpokenField - 1)) + "…"
}

private func duration(_ seconds: Int) -> String {
    if seconds > 0, seconds % 60 == 0 {
        let minutes = seconds / 60
        return minutes == 1 ? "1 minute" : "\(minutes) minutes"
    }
    return seconds == 1 ? "1 second" : "\(seconds) seconds"
}
