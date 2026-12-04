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
            inputPreview: #"{"command": "echo hi ⋯ 12 code points elided ⋯ "#
        )
        #expect(spokenPrompt(request).hasPrefix("Claude wants to run this command: echo hi. "))
    }

    @Test func unreadablePreviewFallsBackToDescription() {
        let request = PermissionRequest(
            requestId: "abcde",
            toolName: "Bash",
            description: "Run shell command",
            inputPreview: "garbage"
        )
        #expect(spokenPrompt(request) == "Claude wants to run this command: Run shell command. Say approve or deny.")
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
}
