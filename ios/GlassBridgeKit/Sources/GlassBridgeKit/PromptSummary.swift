import Foundation

private let maxSpokenField = 120
private let elision = "⋯"

/// One spoken sentence that asks the user to approve or deny a Claude Code tool call.
public func spokenPrompt(_ request: PermissionRequest) -> String {
    let tool = request.toolName.components(separatedBy: "__").last ?? request.toolName
    let sentence: String
    switch tool {
    case "Bash":
        let command = field("command", in: request.inputPreview) ?? request.description
        sentence = "Claude wants to run this command: \(clip(command))."
    case "phone_send_sms":
        let to = field("to", in: request.inputPreview) ?? "someone"
        let body = field("body", in: request.inputPreview) ?? ""
        sentence = "Claude wants to text \(clip(to)): \(clip(body))."
    case "phone_set_timer":
        let seconds = Int(field("seconds", in: request.inputPreview) ?? "") ?? 0
        sentence = "Claude wants to set a timer for \(duration(seconds))."
    default:
        sentence = "Claude wants permission: \(request.description)."
    }
    return "\(sentence) Say approve or deny."
}

/// Reads one field from the JSON preview. A truncated preview is scanned as raw text instead.
private func field(_ key: String, in preview: String) -> String? {
    if let data = preview.data(using: .utf8),
       let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    {
        if let text = object[key] as? String { return text }
        if let number = object[key] as? NSNumber { return number.stringValue }
        return nil
    }
    guard let keyRange = preview.range(of: "\"\(key)\"") else { return nil }
    let rest = preview[keyRange.upperBound...].drop { $0 == " " }
    guard rest.first == ":" else { return nil }
    let value = rest.dropFirst().drop { $0 == " " }
    if value.first == "\"" {
        return quotedText(value.dropFirst())
    }
    let digits = value.prefix { $0.isNumber }
    return digits.isEmpty ? nil : String(digits)
}

/// Text up to the closing quote, or up to the elision marker when the preview was cut short.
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
    return result.components(separatedBy: elision).first?.trimmingCharacters(in: .whitespaces) ?? ""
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
