import Foundation
import GlassBridgeKit
import Observation

enum BridgeError: Error {
    case notConnected
}

/// Keeps one authenticated WebSocket to the paired computer, reconnecting with backoff.
@MainActor @Observable
final class BridgeClient {
    enum State: Equatable {
        case disconnected
        case connecting
        case connected(computerName: String)
    }

    private(set) var state = State.disconnected
    let messages: AsyncStream<InboundMessage>
    private let continuation: AsyncStream<InboundMessage>.Continuation
    private var loop: Task<Void, Never>?
    private var socket: URLSessionWebSocketTask?
    private var lastGoodAddress: String?

    private static let appVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0"

    init() {
        let stream = AsyncStream.makeStream(of: InboundMessage.self)
        messages = stream.stream
        continuation = stream.continuation
    }

    func start(_ host: PairedHost) {
        disconnect()
        loop = Task { await self.run(host) }
    }

    func stop() {
        disconnect()
        state = .disconnected
    }

    func send(_ message: OutboundMessage) async throws {
        guard let socket else { throw BridgeError.notConnected }
        try await socket.send(try encode(message))
    }

    private func disconnect() {
        loop?.cancel()
        loop = nil
        socket?.cancel(with: .goingAway, reason: nil)
        socket = nil
    }

    private func run(_ host: PairedHost) async {
        let session = URLSession(
            configuration: .ephemeral,
            delegate: PinnedSessionDelegate(fingerprint: host.fingerprint),
            delegateQueue: nil
        )
        defer { session.finishTasksAndInvalidate() }
        var failures = 0
        while !Task.isCancelled {
            state = .connecting
            let welcomed = await connectToAnyAddress(host, session: session)
            if Task.isCancelled { return }
            state = .disconnected
            if welcomed { failures = 0 }
            let seconds = ReconnectPolicy.delay(afterFailures: failures)
            failures += 1
            try? await Task.sleep(for: .seconds(seconds))
        }
    }

    /// Returns true if the server welcomed us on some address.
    private func connectToAnyAddress(_ host: PairedHost, session: URLSession) async -> Bool {
        for address in ReconnectPolicy.addressOrder(host.addresses, preferring: lastGoodAddress) {
            if Task.isCancelled { return false }
            if await connect(host, address: address, session: session) { return true }
        }
        return false
    }

    private func connect(_ host: PairedHost, address: String, session: URLSession) async -> Bool {
        guard let url = URL(string: "wss://\(address)/v1/ws") else { return false }
        var request = URLRequest(url: url)
        request.setValue("Bearer \(host.token)", forHTTPHeaderField: "Authorization")
        let task = session.webSocketTask(with: request)
        socket = task
        task.resume()
        let keepAlive = Task { await self.keepAlive() }
        defer {
            keepAlive.cancel()
            task.cancel()
            if socket === task { socket = nil }
        }
        var welcomed = false
        do {
            try await task.send(try encode(.hello(appVersion: Self.appVersion)))
            while true {
                let message = try await nextMessage(task)
                if case .welcome(let computerName) = message {
                    welcomed = true
                    lastGoodAddress = address
                    state = .connected(computerName: computerName)
                }
                continuation.yield(message)
            }
        } catch {
            // Socket closed or failed; the caller decides whether to reconnect.
        }
        return welcomed
    }

    private func keepAlive() async {
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(20))
            guard !Task.isCancelled, let socket else { return }
            do {
                try await ping(socket)
            } catch {
                socket.cancel(with: .goingAway, reason: nil)
                return
            }
        }
    }

    private func ping(_ socket: URLSessionWebSocketTask) async throws {
        try await withCheckedThrowingContinuation { (checked: CheckedContinuation<Void, any Error>) in
            socket.sendPing { error in
                if let error {
                    checked.resume(throwing: error)
                } else {
                    checked.resume()
                }
            }
        }
    }

    /// Skips frames that are not valid inbound messages.
    private func nextMessage(_ task: URLSessionWebSocketTask) async throws -> InboundMessage {
        while true {
            let frame = try await task.receive()
            let data: Data
            switch frame {
            case .string(let text): data = Data(text.utf8)
            case .data(let bytes): data = bytes
            @unknown default: continue
            }
            if let message = try? JSONDecoder().decode(InboundMessage.self, from: data) {
                return message
            }
        }
    }

    private func encode(_ message: OutboundMessage) throws -> URLSessionWebSocketTask.Message {
        let data = try JSONEncoder().encode(message)
        return .string(String(decoding: data, as: UTF8.self))
    }
}
