@testable import GlassBridgeKit

func sampleRequest(_ id: String = "abcde", tool: String = "Bash") -> PermissionRequest {
    PermissionRequest(
        requestId: id,
        toolName: tool,
        description: "Run shell command",
        inputPreview: #"{"command": "ls -la"}"#
    )
}
