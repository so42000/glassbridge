import Foundation
import MWDATCore
import MWDATInputs
import Observation
import UserNotifications

/// Owns glasses registration, the DAT device session, and the double-tap trigger that starts a listen.
@MainActor @Observable
final class GlassesController {
    enum InputMode: Sendable {
        case inputs
        case pauseFallback
        case unavailable
    }

    private(set) var registration = "Unknown"
    private(set) var sessionState = "Off"
    private(set) var inputMode = InputMode.unavailable
    private(set) var notice: String?

    private let onTrigger: () -> Void
    private let onNotice: (String) -> Void

    private static let retryDelay = Duration.seconds(5)
    private static let shortLivedWindow: TimeInterval = 60
    private static let stoppedMessage = "Glasses session stopped. Open GlassBridge to reconnect."

    private var active = false
    private var isRegistered = false
    private var session: DeviceSession?
    private var sessionCreatedAt: Date?
    private var currentIsRetry = false
    private var inputsAttempted = false
    private var registrationTask: Task<Void, Never>?
    private var stateTask: Task<Void, Never>?
    private var inputsTask: Task<Void, Never>?
    private var retryTask: Task<Void, Never>?
    private var errorToken: AnyListenerToken?
    private var deviceSelector: AutoDeviceSelector?
    private var deviceWaitTask: Task<Void, Never>?

    init(isConfigured: Bool, onTrigger: @escaping () -> Void, onNotice: @escaping (String) -> Void) {
        self.onTrigger = onTrigger
        self.onNotice = onNotice
        if isConfigured {
            deviceSelector = AutoDeviceSelector(wearables: Wearables.shared)
            observeRegistration()
        } else {
            registration = "Unavailable"
        }
    }

    /// Starts or stops the device session to match the assistant's enabled state.
    func setActive(_ on: Bool) {
        active = on
        if on {
            openSession(isRetry: false)
        } else {
            closeSession(stopDevice: true)
            sessionState = "Off"
            inputMode = .unavailable
            notice = nil
        }
    }

    func register() {
        Task {
            do {
                try await Wearables.shared.startRegistration()
            } catch {
                self.notice = "Registration failed: \(error.localizedDescription)"
            }
        }
    }

    func unregister() {
        Task {
            do {
                try await Wearables.shared.startUnregistration()
            } catch {
                self.notice = "Unregistration failed: \(error.localizedDescription)"
            }
        }
    }

    /// Restarts the session cycle after a give-up or manual disconnect.
    func reconnect() {
        notice = nil
        closeSession(stopDevice: true)
        openSession(isRetry: false)
    }

    private func observeRegistration() {
        let states = Wearables.shared.registrationStateStream()
        registrationTask = Task {
            for await state in states {
                switch state {
                case .available:
                    self.isRegistered = false
                    self.registration = "Not registered"
                    self.closeSession(stopDevice: true)
                case .registering:
                    self.registration = "Registering…"
                case .registered:
                    self.isRegistered = true
                    self.registration = "Registered"
                    self.openSession(isRetry: false)
                case .unavailable:
                    self.isRegistered = false
                    self.registration = "Unavailable"
                    self.closeSession(stopDevice: true)
                @unknown default:
                    self.registration = "Unknown"
                }
            }
        }
    }

    private func openSession(isRetry: Bool) {
        guard active, isRegistered, session == nil, deviceWaitTask == nil, let selector = deviceSelector else { return }
        sessionState = "Waiting for glasses"
        // createSession throws noEligibleDevice until the glasses report active, so wait for one first.
        deviceWaitTask = Task {
            var sawDevice = false
            for await device in selector.activeDeviceStream() {
                if device != nil {
                    sawDevice = true
                    break
                }
            }
            guard sawDevice, !Task.isCancelled else { return }
            self.deviceWaitTask = nil
            self.startSession(selector, isRetry: isRetry)
        }
    }

    private func startSession(_ selector: AutoDeviceSelector, isRetry: Bool) {
        guard active, isRegistered, session == nil else { return }
        do {
            let created = try Wearables.shared.createSession(
                deviceSelector: selector
            )
            // Subscribe before start() so no state transition is missed.
            let states = created.stateStream()
            session = created
            sessionCreatedAt = .now
            currentIsRetry = isRetry
            inputsAttempted = false
            sessionState = "Starting"
            stateTask = Task {
                for await state in states {
                    switch state {
                    case .idle:
                        self.sessionState = "Idle"
                    case .starting:
                        self.sessionState = "Starting"
                    case .started:
                        self.sessionState = "Started"
                        self.attachInputs(created)
                    case .paused:
                        self.sessionState = "Paused"
                        self.handlePause(created)
                    case .stopping:
                        self.sessionState = "Stopping"
                    case .stopped:
                        self.sessionStopped()
                    @unknown default:
                        self.sessionState = "Unknown"
                    }
                }
            }
            try created.start()
        } catch {
            closeSession(stopDevice: true)
            sessionState = "Failed"
            notice = "Glasses session failed: \(error.localizedDescription)"
        }
    }

    private func attachInputs(_ session: DeviceSession) {
        guard !inputsAttempted else { return }
        inputsAttempted = true
        do {
            guard let inputs = try session.addInputs(configuration: InputsConfiguration(consumeBack: false)) else {
                inputMode = .pauseFallback
                return
            }
            inputMode = .inputs
            // Subscribe immediately: the publisher does not replay.
            errorToken = inputs.errorPublisher.listen { [weak self] error in
                Task { @MainActor in self?.inputsFailed(error) }
            }
            let events = inputs.events
            inputsTask = Task {
                for await event in events {
                    self.handle(event)
                }
            }
        } catch {
            inputMode = .pauseFallback
            notice = "Glasses input error: \(error.localizedDescription)"
        }
    }

    private func handle(_ event: InputEvent) {
        switch event {
        case .select:
            if event.source == .captouch { onTrigger() }
        case .capture(let pressType, _, _):
            if pressType == .shortPress { onTrigger() }
        case .nav, .back, .button, .drag:
            break
        @unknown default:
            break
        }
    }

    private func inputsFailed(_ error: InputsError) {
        switch error {
        case .permissionDenied:
            inputMode = .pauseFallback
        @unknown default:
            notice = "Glasses input error: \(error)"
        }
    }

    private func handlePause(_ session: DeviceSession) {
        if inputMode == .pauseFallback {
            // Without Inputs, each touchpad pause counts as the trigger; resume straight away.
            onTrigger()
            session.resume()
        } else {
            onNotice("Glasses paused. Tap once to resume.")
        }
    }

    private func sessionStopped() {
        let shortLived = sessionCreatedAt.map { Date.now.timeIntervalSince($0) < Self.shortLivedWindow } ?? false
        let giveUp = currentIsRetry && shortLived
        closeSession(stopDevice: false)
        sessionState = "Stopped"
        guard active, isRegistered else { return }
        if giveUp {
            postStoppedNotification()
        } else {
            scheduleRetry()
        }
    }

    private func scheduleRetry() {
        retryTask = Task {
            try? await Task.sleep(for: Self.retryDelay)
            guard !Task.isCancelled else { return }
            self.openSession(isRetry: true)
        }
    }

    private func postStoppedNotification() {
        notice = Self.stoppedMessage
        let center = UNUserNotificationCenter.current()
        Task {
            _ = try? await center.requestAuthorization(options: [.alert, .sound])
            let content = UNMutableNotificationContent()
            content.body = Self.stoppedMessage
            let request = UNNotificationRequest(identifier: "glassbridge.glasses-stopped", content: content, trigger: nil)
            try? await center.add(request)
        }
    }

    private func closeSession(stopDevice: Bool) {
        retryTask?.cancel()
        retryTask = nil
        deviceWaitTask?.cancel()
        deviceWaitTask = nil
        stateTask?.cancel()
        stateTask = nil
        inputsTask?.cancel()
        inputsTask = nil
        errorToken = nil
        if stopDevice { session?.stop() }
        session = nil
        sessionCreatedAt = nil
        inputMode = .unavailable
        sessionState = "Not started"
    }
}
