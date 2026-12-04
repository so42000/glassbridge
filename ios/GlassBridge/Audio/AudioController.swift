import AVFAudio
import GlassBridgeKit

/// Owns the shared AVAudioSession and switches it between the assistant phases.
@MainActor
final class AudioController {
    enum Phase: Equatable {
        case off
        /// Session kept active by a silent loop so the app can take a trigger in the background.
        case armed
        case listening
        case speaking
    }

    private(set) var phase = Phase.off
    private let session = AVAudioSession.sharedInstance()
    private var keepAlive: AVAudioPlayer?

    func set(_ next: Phase) throws {
        guard next != phase else { return }
        switch next {
        case .off:
            keepAlive = nil
            try session.setActive(false, options: .notifyOthersOnDeactivation)
        case .armed:
            try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)
            let loop = try AVAudioPlayer(data: sineWAV(frequency: 0, durationMs: 1000))
            loop.numberOfLoops = -1
            loop.play()
            keepAlive = loop
        case .listening:
            keepAlive = nil
            try session.setCategory(.playAndRecord, mode: .default, options: [.allowBluetoothHFP, .duckOthers])
            try session.setActive(true)
            if let glasses = session.availableInputs?.first(where: { $0.portType == .bluetoothHFP }) {
                try session.setPreferredInput(glasses)
            }
        case .speaking:
            keepAlive = nil
            try session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
            try session.setActive(true)
        }
        phase = next
    }

    /// Returns when the audio route changes or after one second, whichever comes first.
    func settleRoute() async {
        await withTaskGroup(of: Void.self) { group in
            group.addTask {
                for await _ in NotificationCenter.default.notifications(named: AVAudioSession.routeChangeNotification) {
                    return
                }
            }
            group.addTask {
                try? await Task.sleep(for: .seconds(1))
            }
            await group.next()
            group.cancelAll()
        }
    }
}
