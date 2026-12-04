import AVFAudio
import GlassBridgeKit

/// Plays the short cues that mark listening, sent, and error states.
@MainActor
final class EarconPlayer {
    private var player: AVAudioPlayer?

    func play(_ earcon: Earcon) throws {
        let wav = switch earcon {
        case .listen: sineWAV(frequency: 880, durationMs: 120)
        case .sent: sineWAV(frequency: 660, durationMs: 80)
        case .error: sineWAV(frequency: 220, durationMs: 250)
        }
        let next = try AVAudioPlayer(data: wav)
        player = next
        next.play()
    }
}
