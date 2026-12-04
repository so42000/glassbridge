/// Turns a reply into words for text-to-speech: markdown markers go, links become "a link".
/// `#` and `>` are removed only at line start; backticks, `*` and `_` are removed everywhere.
public func speakable(_ text: String) -> String {
    var result = text.replacing(/\[([^\]]*)\]\([^)]*\)/) { String($0.output.1) }
    result = result.replacing(/https?:\/\/\S+/, with: "a link")
    result = result.replacing(/^[ \t]*[#>]+[ \t]*/.anchorsMatchLineEndings(), with: "")
    result = result.replacing(/[`*_]/, with: "")
    return result.split(whereSeparator: \.isWhitespace).joined(separator: " ")
}
