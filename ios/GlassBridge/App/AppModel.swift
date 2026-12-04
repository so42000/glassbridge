import Foundation
import GlassBridgeKit
import MWDATCore
import Observation

struct TranscriptEntry: Identifiable, Equatable, Sendable {
    enum Speaker: Sendable {
        case user
        case computer
        case error
    }

    let id = UUID()
    let speaker: Speaker
    let text: String
}

@MainActor @Observable
final class AppModel {
    private(set) var pairedHost: PairedHost?
    private(set) var pendingPairing: PairingInfo?
    private(set) var errorMessage: String?
    let wearablesError: String?
    let bridge: BridgeClient
    let assistant: AssistantCoordinator
    let glasses: GlassesController

    init(wearablesError: String?) {
        self.wearablesError = wearablesError
        let bridge = BridgeClient()
        self.bridge = bridge
        let assistant = AssistantCoordinator(bridge: bridge)
        self.assistant = assistant
        glasses = GlassesController(
            isConfigured: wearablesError == nil,
            onTrigger: { assistant.trigger() },
            onNotice: { assistant.speakNotice($0) }
        )
        do {
            pairedHost = try HostStore.load()
        } catch {
            errorMessage = "Could not read the paired computer: \(error)"
        }
        if let pairedHost { bridge.start(pairedHost) }
        let messages = bridge.messages
        Task {
            for await message in messages {
                self.handle(message)
            }
        }
        if assistant.isEnabled { glasses.setActive(true) }
    }

    func setAssistantEnabled(_ on: Bool) {
        assistant.setEnabled(on)
        glasses.setActive(on)
    }

    func handleIncomingURL(_ url: URL) {
        let isGlassesCallback = URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?.contains { $0.name == "metaWearablesAction" } ?? false
        if isGlassesCallback {
            Task {
                do {
                    _ = try await Wearables.shared.handleUrl(url)
                } catch {
                    self.errorMessage = "Glasses callback failed: \(error.localizedDescription)"
                }
            }
            return
        }
        guard url.host() == "pair" else { return }
        do {
            pendingPairing = try PairingInfo.parse(url)
        } catch {
            errorMessage = "Invalid pairing link: \(error)"
        }
    }

    func pair(_ info: PairingInfo, deviceName: String) async throws {
        let host = try await PairingClient.pair(info, deviceName: deviceName)
        try HostStore.save(host)
        pairedHost = host
        pendingPairing = nil
        bridge.start(host)
    }

    func cancelPairing() {
        pendingPairing = nil
    }

    func updateAddresses(_ addresses: [String]) throws {
        guard var host = pairedHost else { return }
        host.addresses = addresses
        try HostStore.save(host)
        pairedHost = host
        bridge.start(host)
    }

    func unpair() throws {
        try HostStore.delete()
        bridge.stop()
        pairedHost = nil
    }

    private func handle(_ message: InboundMessage) {
        if case .welcome(let computerName) = message {
            rememberComputerName(computerName)
        }
        assistant.receive(message)
    }

    private func rememberComputerName(_ name: String) {
        guard var host = pairedHost, host.computerName != name else { return }
        host.computerName = name
        do {
            try HostStore.save(host)
            pairedHost = host
        } catch {
            errorMessage = "Could not save the computer name: \(error)"
        }
    }
}
