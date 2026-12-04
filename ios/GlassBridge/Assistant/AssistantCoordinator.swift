import Foundation
import GlassBridgeKit
import Observation

/// Runs the pure assistant reducer and performs its effects on the phone's audio, speech, and bridge.
@MainActor @Observable
final class AssistantCoordinator {
    private(set) var state = AssistantState()
    private(set) var transcript: [TranscriptEntry] = []

    private let bridge: BridgeClient
    private let audio = AudioController()
    private let earcons = EarconPlayer()
    private let listener = SpeechListener()
    private let tts = Speaker()
    private let notifications: NotificationRouter
    private let executor: ActionExecutor

    private static let transcriptLimit = 50
    private static let enabledKey = "assistantEnabled"
    private static let serverSpeechKey = "allowServerSpeech"

    var isEnabled: Bool {
        if case .off = state.mode { false } else { true }
    }

    init(bridge: BridgeClient) {
        self.bridge = bridge
        let notifications = NotificationRouter()
        self.notifications = notifications
        executor = ActionExecutor(notifications: notifications)
        notifications.onVerdict = { [weak self] id, allow in self?.answer(id, allow: allow) }
        notifications.onActionTapped = { [weak self] json in Task { await self?.executor.runTapped(json) } }
        notifications.start()
        tts.onFinish = { [weak self] in self?.feed(.speechFinished) }
        listener.onFinal = { [weak self] text in self?.feed(.transcript(text)) }
        if UserDefaults.standard.bool(forKey: Self.enabledKey) {
            feed(.enabled(true))
        }
    }

    func setEnabled(_ on: Bool) {
        UserDefaults.standard.set(on, forKey: Self.enabledKey)
        feed(.enabled(on))
    }

    func trigger() {
        // A notice may still be speaking; stop it before the listen starts.
        tts.stop()
        feed(.trigger)
    }

    /// Speaks a status notice while idle; the speech-finished path then re-arms audio.
    func speakNotice(_ text: String) {
        guard isEnabled, case .idle = state.mode else { return }
        attempt { try audio.set(.speaking) }
        tts.speak(text)
    }

    /// Applies one inbound bridge message to the assistant.
    func receive(_ message: InboundMessage) {
        switch message {
        case .reply(_, let text):
            record(.computer, text)
            feed(.reply(text))
        case .error(let text):
            record(.error, text)
        case .permissionRequest(let request):
            notifications.postPermission(request)
            feed(.permission(request))
        case .action(let action):
            Task { await self.runAction(action) }
        case .welcome, .ack:
            break
        }
    }

    private func feed(_ event: AssistantEvent) {
        let effects = reduce(&state, event)
        run(effects)
    }

    private func run(_ effects: [AssistantEffect]) {
        // Stop the listener and speaker before the audio session changes category.
        for effect in effects {
            switch effect {
            case .stopListening: listener.cancel()
            case .stopSpeaking: tts.stop()
            default: break
            }
        }
        syncAudio()
        for effect in effects {
            perform(effect)
        }
    }

    private func perform(_ effect: AssistantEffect) {
        switch effect {
        case .startListening:
            startListening()
        case .finishListening:
            listener.finish()
        case .stopListening, .stopSpeaking:
            break
        case .send(let text):
            record(.user, text)
            let id = UUID().uuidString
            Task { await self.deliver(.utterance(id: id, text: text)) }
        case .sendVerdict(let id, let allow):
            sendVerdict(id, allow: allow)
        case .speak(let text):
            tts.speak(text)
        case .earcon(.listen):
            // Played by startListening after the glasses route settles.
            break
        case .earcon(let earcon):
            attempt { try earcons.play(earcon) }
        }
    }

    private func startListening() {
        Task {
            await self.audio.settleRoute()
            guard case .listening = self.state.mode else { return }
            self.attempt { try self.earcons.play(.listen) }
            do {
                try self.listener.start(allowServerSpeech: UserDefaults.standard.bool(forKey: Self.serverSpeechKey))
            } catch {
                self.record(.error, error.localizedDescription)
                self.feed(.transcript(""))
            }
        }
    }

    private func syncAudio() {
        let phase: AudioController.Phase
        switch state.mode {
        case .off: phase = .off
        case .idle: phase = .armed
        case .listening: phase = .listening
        case .speaking: phase = .speaking
        }
        attempt { try audio.set(phase) }
    }

    private func deliver(_ message: OutboundMessage) async {
        do {
            try await bridge.send(message)
        } catch {
            record(.error, "Message not sent: \(error)")
        }
    }

    /// Resolves a permission request from its card or notification; the reducer drops it from pending.
    func answer(_ requestId: String, allow: Bool) {
        sendVerdict(requestId, allow: allow)
        feed(.resolvedElsewhere(requestId))
    }

    private func sendVerdict(_ requestId: String, allow: Bool) {
        notifications.removePermission(requestId)
        Task { await self.deliver(.verdict(requestId: requestId, behavior: allow ? .allow : .deny)) }
    }

    private func runAction(_ action: PhoneAction) async {
        let result = await executor.execute(action)
        if result.status == .failed {
            record(.error, result.message)
        }
        await deliver(.actionResult(id: action.id, status: result.status, message: result.message))
    }

    private func attempt(_ body: () throws -> Void) {
        do {
            try body()
        } catch {
            record(.error, error.localizedDescription)
        }
    }

    private func record(_ who: TranscriptEntry.Speaker, _ text: String) {
        transcript.append(TranscriptEntry(speaker: who, text: text))
        if transcript.count > Self.transcriptLimit {
            transcript.removeFirst(transcript.count - Self.transcriptLimit)
        }
    }
}
