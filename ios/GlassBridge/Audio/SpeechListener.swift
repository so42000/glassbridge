import AVFAudio
import Foundation
import GlassBridgeKit
import Speech

struct SpeechUnavailable: LocalizedError {
    let errorDescription: String?
}

/// Captures one utterance from the audio input and reports its final transcript once.
@MainActor
final class SpeechListener {
    private enum Stage {
        case idle
        case capturing
        /// Audio input is closed; waiting for the recognizer's final result.
        case draining
    }

    /// Called exactly once per `start`, with "" when nothing was heard.
    var onFinal: ((String) -> Void)?

    private let engine = AVAudioEngine()
    private var stage = Stage.idle
    private var generation = 0
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var transcript = ""
    private var endpointer = Endpointer()
    private var ticker: Task<Void, Never>?
    private var configurationChanges: Task<Void, Never>?

    func start(allowServerSpeech: Bool) throws {
        cancel()
        guard let recognizer = SFSpeechRecognizer(locale: Locale.current) else {
            throw SpeechUnavailable(errorDescription: unavailableMessage)
        }
        let onDevice = recognizer.supportsOnDeviceRecognition
        if !onDevice && !allowServerSpeech {
            throw SpeechUnavailable(errorDescription: unavailableMessage)
        }
        guard recognizer.isAvailable else {
            throw SpeechUnavailable(errorDescription: "Speech recognition is unavailable right now.")
        }

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.addsPunctuation = true
        request.contextualStrings = ["Claude", "approve", "deny"]
        request.requiresOnDeviceRecognition = onDevice

        generation += 1
        let current = generation
        stage = .capturing
        transcript = ""
        endpointer = Endpointer()
        endpointer.start(at: Self.now)
        self.request = request
        task = recognizer.recognitionTask(with: request) { [weak self] result, error in
            let text = result?.bestTranscription.formattedString
            let isFinal = result?.isFinal ?? false
            let failed = error != nil
            Task { @MainActor in
                self?.receive(generation: current, text: text, isFinal: isFinal, failed: failed)
            }
        }
        installTap(request)
        do {
            engine.prepare()
            try engine.start()
        } catch {
            cancel()
            throw error
        }
        observeConfigurationChanges()
        ticker = Task { await self.tick(generation: current) }
    }

    /// Closes the audio input now. The final transcript arrives through `onFinal`.
    func finish() {
        guard stage == .capturing else { return }
        stopCapture()
        stage = .draining
        request?.endAudio()
    }

    /// Drops the current capture without reporting a transcript.
    func cancel() {
        generation += 1
        task?.cancel()
        task = nil
        stopCapture()
        stage = .idle
        request = nil
    }

    private var unavailableMessage: String {
        "On-device speech isn't available for \(Locale.current.identifier). Download it in Settings > General > Keyboard > Dictation, or allow server recognition in GlassBridge settings."
    }

    private static var now: Double {
        ProcessInfo.processInfo.systemUptime
    }

    private func tick(generation current: Int) async {
        while !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(100))
            guard current == generation, stage == .capturing else { return }
            if endpointer.shouldEnd(at: Self.now) {
                finish()
            }
        }
    }

    private func receive(generation current: Int, text: String?, isFinal: Bool, failed: Bool) {
        guard current == generation, stage != .idle else { return }
        if let text {
            transcript = text
            if stage == .capturing { endpointer.partial(at: Self.now) }
        }
        guard isFinal || failed else { return }
        let final = transcript
        endRecognition()
        onFinal?(final)
    }

    private func endRecognition() {
        stopCapture()
        task = nil
        request = nil
        stage = .idle
    }

    private func stopCapture() {
        ticker?.cancel()
        ticker = nil
        configurationChanges?.cancel()
        configurationChanges = nil
        if engine.isRunning { engine.stop() }
        engine.inputNode.removeTap(onBus: 0)
    }

    private func installTap(_ request: SFSpeechAudioBufferRecognitionRequest) {
        let format = engine.inputNode.outputFormat(forBus: 0)
        engine.inputNode.installTap(onBus: 0, bufferSize: 1024, format: format, block: Self.tapBlock(request))
    }

    /// The tap runs on the audio render thread. Built in a nonisolated context so it does not inherit MainActor isolation.
    private nonisolated static func tapBlock(_ request: SFSpeechAudioBufferRecognitionRequest) -> AVAudioNodeTapBlock {
        nonisolated(unsafe) let sink = request
        return { buffer, _ in sink.append(buffer) }
    }

    /// The route change restarts the engine with a new format; reinstall the tap.
    private func observeConfigurationChanges() {
        configurationChanges = Task {
            for await _ in NotificationCenter.default.notifications(named: .AVAudioEngineConfigurationChange, object: engine) {
                self.restartTap()
            }
        }
    }

    private func restartTap() {
        guard stage == .capturing, let request else { return }
        engine.inputNode.removeTap(onBus: 0)
        installTap(request)
        do {
            engine.prepare()
            try engine.start()
        } catch {
            finish()
        }
    }
}
