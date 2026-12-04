import Testing
@testable import GlassBridgeKit

@Suite struct PromptSummaryTests {
    @Test func bashCommandIsSpokenVerbatim() {
        #expect(spokenPrompt(sampleRequest()) == "Claude wants to run this command: ls -la. Say approve or deny.")
    }

    @Test func smsIsSpokenWithRecipientAndBody() {
        let request = PermissionRequest(
            requestId: "abcde",
            toolName: "mcp__glassbridge__phone_send_sms",
            description: "Send a text",
            inputPreview: #"{"to": "+15551234567", "body": "running late"}"#
        )
        #expect(spokenPrompt(request) == "Claude wants to text +15551234567: running late. Say approve or deny.")
    }

    @Test func truncatedPreviewFallsBackToRegex() {
        let request = PermissionRequest(
            requestId: "abcde",
            toolName: "Bash",
            description: "Run shell command",
            inputPreview: #"{"command": "echo hi"#
        )
        #expect(spokenPrompt(request) == "Claude wants to run this command: echo hi. Say approve or deny.")
    }

    @Test func unreadablePreviewFallsBackToGenericBashSummary() {
        let request = PermissionRequest(
            requestId: "abcde",
            toolName: "Bash",
            description: "Run shell command",
            inputPreview: "garbage"
        )
        #expect(spokenPrompt(request) == "Claude wants to run a command: Run shell command. Say approve or deny.")
    }

    @Test func longCommandIsClippedTo120Characters() {
        let long = String(repeating: "a", count: 300)
        let request = PermissionRequest(
            requestId: "abcde",
            toolName: "Bash",
            description: "Run shell command",
            inputPreview: #"{"command": "\#(long)"}"#
        )
        let spoken = spokenPrompt(request)
        #expect(spoken.contains(String(repeating: "a", count: 119) + "…"))
        #expect(!spoken.contains(String(repeating: "a", count: 120)))
    }

    @Test func timerIsSpokenInMinutes() {
        let request = PermissionRequest(
            requestId: "abcde",
            toolName: "mcp__glassbridge__phone_set_timer",
            description: "Set a timer",
            inputPreview: #"{"seconds": 300}"#
        )
        #expect(spokenPrompt(request) == "Claude wants to set a timer for 5 minutes. Say approve or deny.")
    }

    @Test func callOpenUrlAndNavigateAreSpoken() {
        let call = PermissionRequest(
            requestId: "abcde",
            toolName: "mcp__glassbridge__phone_call",
            description: "Call",
            inputPreview: #"{"number": "5551234567"}"#
        )
        #expect(promptSummary(call) == "call 5551234567")

        let link = PermissionRequest(
            requestId: "abcde",
            toolName: "mcp__glassbridge__phone_open_url",
            description: "Open a link",
            inputPreview: #"{"url": "https://example.com/a/b?c=d"}"#
        )
        #expect(promptSummary(link) == "open example.com")

        let route = PermissionRequest(
            requestId: "abcde",
            toolName: "mcp__glassbridge__phone_navigate",
            description: "Get directions",
            inputPreview: #"{"destination": "Airport"}"#
        )
        #expect(promptSummary(route) == "start directions to Airport")
    }

    @Test func computerToolsAreSpokenInPlainWords() {
        let media = PermissionRequest(
            requestId: "abcde",
            toolName: "mcp__glassbridge__computer_media",
            description: "Media key",
            inputPreview: #"{"command": "play_pause"}"#
        )
        #expect(promptSummary(media) == "press play pause on your computer")

        let lock = PermissionRequest(
            requestId: "abcde",
            toolName: "mcp__glassbridge__computer_lock",
            description: "Lock",
            inputPreview: "{}"
        )
        #expect(promptSummary(lock) == "lock your computer")

        let open = PermissionRequest(
            requestId: "abcde",
            toolName: "mcp__glassbridge__computer_open",
            description: "Open",
            inputPreview: #"{"target": "Notepad"}"#
        )
        #expect(promptSummary(open) == "open Notepad on your computer")
    }

    @Test func editSpeaksOnlyTheFileName() {
        let request = PermissionRequest(
            requestId: "abcde",
            toolName: "Edit",
            description: "Edit a file",
            inputPreview: #"{"file_path": "/home/deck/src/app.ts"}"#
        )
        #expect(promptSummary(request) == "edit the file app.ts")
    }

    @Test func flashlightAndAlarmAreSpoken() {
        let light = PermissionRequest(
            requestId: "abcde",
            toolName: "mcp__glassbridge__phone_flashlight",
            description: "Flashlight",
            inputPreview: #"{"on": true}"#
        )
        #expect(promptSummary(light) == "turn the flashlight on")

        let alarm = PermissionRequest(
            requestId: "abcde",
            toolName: "mcp__glassbridge__phone_set_alarm",
            description: "Set an alarm",
            inputPreview: #"{"time": "07:30"}"#
        )
        #expect(promptSummary(alarm) == "set an alarm for 07:30")
    }

    @Test func unknownToolFallsBackToItsDescription() {
        let request = PermissionRequest(
            requestId: "abcde",
            toolName: "mcp__other__search",
            description: "Search the web",
            inputPreview: "{}"
        )
        #expect(promptSummary(request) == "use search: Search the web")
    }
}
