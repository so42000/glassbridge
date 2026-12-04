import Foundation

/// Any JSON value. Used for phone action arguments, which are not a fixed shape on the wire.
public enum JSONValue: Codable, Equatable, Sendable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Double.self) {
            self = .number(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([JSONValue].self) {
            self = .array(value)
        } else {
            self = .object(try container.decode([String: JSONValue].self))
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null: try container.encodeNil()
        case .bool(let value): try container.encode(value)
        case .number(let value): try container.encode(value)
        case .string(let value): try container.encode(value)
        case .array(let value): try container.encode(value)
        case .object(let value): try container.encode(value)
        }
    }
}

public struct PermissionRequest: Equatable, Sendable, Decodable {
    public let requestId: String
    public let toolName: String
    public let description: String
    public let inputPreview: String

    public init(requestId: String, toolName: String, description: String, inputPreview: String) {
        self.requestId = requestId
        self.toolName = toolName
        self.description = description
        self.inputPreview = inputPreview
    }

    enum CodingKeys: String, CodingKey {
        case requestId = "request_id"
        case toolName = "tool_name"
        case description
        case inputPreview = "input_preview"
    }
}

public struct PhoneAction: Equatable, Sendable, Decodable {
    public let id: String
    /// Phone tool name without the `phone_` prefix, e.g. `set_timer`.
    public let name: String
    public let args: [String: JSONValue]

    public init(id: String, name: String, args: [String: JSONValue]) {
        self.id = id
        self.name = name
        self.args = args
    }
}

public enum InboundMessage: Equatable, Sendable, Decodable {
    case welcome(computerName: String)
    case ack(id: String)
    case reply(id: String, text: String)
    case permissionRequest(PermissionRequest)
    case action(PhoneAction)
    case error(message: String)

    private enum Kind: String, Decodable {
        case welcome, ack, reply, permissionRequest = "permission_request", action, error
    }

    private struct Envelope: Decodable {
        let type: Kind
    }

    private struct Welcome: Decodable {
        let computerName: String
        enum CodingKeys: String, CodingKey { case computerName = "computer_name" }
    }

    private struct Ack: Decodable { let id: String }
    private struct Reply: Decodable { let id: String; let text: String }
    private struct ErrorBody: Decodable { let message: String }

    public init(from decoder: any Decoder) throws {
        switch try Envelope(from: decoder).type {
        case .welcome: self = .welcome(computerName: try Welcome(from: decoder).computerName)
        case .ack: self = .ack(id: try Ack(from: decoder).id)
        case .reply:
            let body = try Reply(from: decoder)
            self = .reply(id: body.id, text: body.text)
        case .permissionRequest: self = .permissionRequest(try PermissionRequest(from: decoder))
        case .action: self = .action(try PhoneAction(from: decoder))
        case .error: self = .error(message: try ErrorBody(from: decoder).message)
        }
    }
}

public enum Behavior: String, Equatable, Sendable, Encodable {
    case allow, deny
}

public enum ActionStatus: String, Equatable, Sendable, Encodable {
    case done
    case pendingUserTap = "pending_user_tap"
    case failed
}

public enum OutboundMessage: Equatable, Sendable, Encodable {
    case hello(appVersion: String)
    case utterance(id: String, text: String)
    case verdict(requestId: String, behavior: Behavior)
    case actionResult(id: String, status: ActionStatus, message: String)

    /// Flat wire shape: fields that do not apply to a message type are omitted.
    private struct Wire: Encodable {
        let type: String
        var v: Int?
        var appVersion: String?
        var id: String?
        var text: String?
        var requestId: String?
        var behavior: Behavior?
        var status: ActionStatus?
        var message: String?

        enum CodingKeys: String, CodingKey {
            case type, v, id, text, behavior, status, message
            case appVersion = "app_version"
            case requestId = "request_id"
        }
    }

    private var wire: Wire {
        switch self {
        case .hello(let appVersion):
            Wire(type: "hello", v: 1, appVersion: appVersion)
        case .utterance(let id, let text):
            Wire(type: "utterance", id: id, text: text)
        case .verdict(let requestId, let behavior):
            Wire(type: "verdict", requestId: requestId, behavior: behavior)
        case .actionResult(let id, let status, let message):
            Wire(type: "action_result", id: id, status: status, message: message)
        }
    }

    public func encode(to encoder: any Encoder) throws {
        try wire.encode(to: encoder)
    }
}
