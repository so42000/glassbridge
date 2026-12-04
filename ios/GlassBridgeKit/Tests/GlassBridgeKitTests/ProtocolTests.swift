import Foundation
import Testing
@testable import GlassBridgeKit

private func decode(_ json: String) throws -> InboundMessage {
    try JSONDecoder().decode(InboundMessage.self, from: Data(json.utf8))
}

private func encodedObject(_ message: OutboundMessage) throws -> [String: Any] {
    let data = try JSONEncoder().encode(message)
    return try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
}

@Suite struct ProtocolTests {
    @Test func decodesWelcome() throws {
        let m = try decode(#"{"type":"welcome","v":1,"server_version":"0.1.0","computer_name":"DESK"}"#)
        #expect(m == .welcome(computerName: "DESK"))
    }

    @Test func decodesAck() throws {
        #expect(try decode(#"{"type":"ack","id":"u1"}"#) == .ack(id: "u1"))
    }

    @Test func decodesReply() throws {
        #expect(try decode(#"{"type":"reply","id":"r1","text":"Hello"}"#) == .reply(id: "r1", text: "Hello"))
    }

    @Test func decodesPermissionRequest() throws {
        let m = try decode(#"""
        {"type":"permission_request","request_id":"abcde","tool_name":"Bash","description":"Run shell command","input_preview":"{\"command\": \"ls -la\"}"}
        """#)
        #expect(m == .permissionRequest(PermissionRequest(
            requestId: "abcde",
            toolName: "Bash",
            description: "Run shell command",
            inputPreview: #"{"command": "ls -la"}"#
        )))
    }

    @Test func decodesActionWithArgs() throws {
        let m = try decode(#"{"type":"action","id":"a1","name":"set_timer","args":{"seconds":300,"label":null}}"#)
        #expect(m == .action(PhoneAction(id: "a1", name: "set_timer", args: ["seconds": .number(300), "label": .null])))
    }

    @Test func decodesError() throws {
        #expect(try decode(#"{"type":"error","message":"unknown request_id"}"#) == .error(message: "unknown request_id"))
    }

    @Test func encodesHello() throws {
        let obj = try encodedObject(.hello(appVersion: "1.0"))
        #expect(obj["type"] as? String == "hello")
        #expect(obj["v"] as? Int == 1)
        #expect(obj["app_version"] as? String == "1.0")
    }

    @Test func encodesUtterance() throws {
        let obj = try encodedObject(.utterance(id: "u1", text: "hi"))
        #expect(obj["type"] as? String == "utterance")
        #expect(obj["id"] as? String == "u1")
        #expect(obj["text"] as? String == "hi")
        #expect(obj.count == 3)
    }

    @Test func encodesVerdict() throws {
        let obj = try encodedObject(.verdict(requestId: "abcde", behavior: .allow))
        #expect(obj["type"] as? String == "verdict")
        #expect(obj["request_id"] as? String == "abcde")
        #expect(obj["behavior"] as? String == "allow")
    }

    @Test func encodesActionResult() throws {
        let obj = try encodedObject(.actionResult(id: "a1", status: .pendingUserTap, message: "Tap it"))
        #expect(obj["type"] as? String == "action_result")
        #expect(obj["status"] as? String == "pending_user_tap")
        #expect(obj["message"] as? String == "Tap it")
    }
}
