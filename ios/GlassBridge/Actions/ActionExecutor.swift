import AVFoundation
import AlarmKit
import Foundation
import GlassBridgeKit
import MediaPlayer
import MessageUI
import UIKit

/// Runs validated phone actions on this iPhone and reports one result per action.
@MainActor
final class ActionExecutor {
    private let notifications: NotificationRouter
    private let composeDelegate = MessageComposeDelegate()

    init(notifications: NotificationRouter) {
        self.notifications = notifications
    }

    /// Runs an action from the host. Commands that need the app in front become a notification tap while backgrounded.
    func execute(_ action: PhoneAction) async -> (status: ActionStatus, message: String) {
        let command: PhoneCommand
        do {
            command = try decodeAction(action)
        } catch {
            return (.failed, Self.describe(error))
        }
        let inForeground = UIApplication.shared.applicationState == .active
        switch command {
        case .openURL, .call, .sms, .navigate:
            guard inForeground else { return await pend(command, action) }
            return await perform(command)
        case .flashlight(let on):
            do {
                try flashlight(on)
                return (.done, "flashlight \(on ? "on" : "off")")
            } catch {
                guard !inForeground else { return (.failed, error.localizedDescription) }
                return await pend(command, action)
            }
        case .alarm, .timer, .music:
            return await perform(command)
        }
    }

    /// Runs a command the user tapped on a pending notification. The host already has its result, so none is sent.
    func runTapped(_ storedJSON: String) async {
        guard
            let stored = try? JSONDecoder().decode(StoredAction.self, from: Data(storedJSON.utf8)),
            let command = try? decodeAction(PhoneAction(id: stored.id, name: stored.name, args: stored.args))
        else { return }
        _ = await perform(command)
    }

    private func perform(_ command: PhoneCommand) async -> (status: ActionStatus, message: String) {
        switch command {
        case .openURL(let url), .call(let url), .navigate(let url):
            return await open(url)
        case .sms(let recipient, let body):
            return await sendSMS(recipient: recipient, body: body)
        case .alarm(let hour, let minute, let label):
            return await setAlarm(hour: hour, minute: minute, label: label)
        case .timer(let seconds, let label):
            return await setTimer(seconds: seconds, label: label)
        case .music(let music):
            return playMusic(music)
        case .flashlight(let on):
            do {
                try flashlight(on)
                return (.done, "flashlight \(on ? "on" : "off")")
            } catch {
                return (.failed, error.localizedDescription)
            }
        }
    }

    private func pend(_ command: PhoneCommand, _ action: PhoneAction) async -> (status: ActionStatus, message: String) {
        let stored = StoredAction(id: action.id, name: action.name, args: action.args)
        guard
            let data = try? JSONEncoder().encode(stored),
            await notifications.postPendingAction(id: action.id, summary: actionSummary(command), actionJSON: String(decoding: data, as: UTF8.self))
        else {
            return (.failed, "Allow notifications for GlassBridge in Settings")
        }
        return (.pendingUserTap, "waiting for a tap on the phone")
    }

    private func open(_ url: URL) async -> (status: ActionStatus, message: String) {
        let opened = await UIApplication.shared.open(url)
        return opened ? (.done, "opened") : (.failed, "iOS refused to open the link")
    }

    private func sendSMS(recipient: String, body: String) async -> (status: ActionStatus, message: String) {
        if MFMessageComposeViewController.canSendText(), let presenter = topViewController() {
            let composer = MFMessageComposeViewController()
            composer.recipients = [recipient]
            composer.body = body
            composer.messageComposeDelegate = composeDelegate
            presenter.present(composer, animated: true)
            return (.done, "opened")
        }
        let encoded = body.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        guard let url = URL(string: "sms:\(recipient)&body=\(encoded)") else {
            return (.failed, "invalid message")
        }
        return await open(url)
    }

    private func setAlarm(hour: Int, minute: Int, label: String?) async -> (status: ActionStatus, message: String) {
        guard await alarmsAllowed() else { return (.failed, Self.alarmsDenied) }
        let time = String(format: "%02d:%02d", hour, minute)
        guard let fireDate = Calendar.current.nextDate(
            after: .now,
            matching: DateComponents(hour: hour, minute: minute),
            matchingPolicy: .nextTime
        ) else {
            return (.failed, "no upcoming \(time)")
        }
        let configuration = AlarmManager.AlarmConfiguration<GlassBridgeAlarmMetadata>.alarm(
            schedule: .fixed(fireDate),
            attributes: alarmAttributes(title: label ?? "Alarm")
        )
        do {
            _ = try await AlarmManager.shared.schedule(id: UUID(), configuration: configuration)
            return (.done, "alarm set for \(time)")
        } catch {
            return (.failed, error.localizedDescription)
        }
    }

    private func setTimer(seconds: Int, label: String?) async -> (status: ActionStatus, message: String) {
        guard await alarmsAllowed() else { return (.failed, Self.alarmsDenied) }
        let configuration = AlarmManager.AlarmConfiguration<GlassBridgeAlarmMetadata>.timer(
            duration: TimeInterval(seconds),
            attributes: alarmAttributes(title: label ?? "Timer")
        )
        do {
            _ = try await AlarmManager.shared.schedule(id: UUID(), configuration: configuration)
            let spoken = seconds % 60 == 0 ? "\(seconds / 60) minutes" : "\(seconds) seconds"
            return (.done, "timer set for \(spoken)")
        } catch {
            return (.failed, error.localizedDescription)
        }
    }

    private func playMusic(_ command: MusicCommand) -> (status: ActionStatus, message: String) {
        let player = MPMusicPlayerController.systemMusicPlayer
        switch command {
        case .play: player.play()
        case .pause: player.pause()
        case .next: player.skipToNextItem()
        case .previous: player.skipToPreviousItem()
        }
        return (.done, "\(command.rawValue) sent to Apple Music")
    }

    private func flashlight(_ on: Bool) throws {
        guard let device = AVCaptureDevice.default(for: .video), device.hasTorch else {
            throw ActionFailure.noTorch
        }
        try device.lockForConfiguration()
        defer { device.unlockForConfiguration() }
        device.torchMode = on ? .on : .off
    }

    /// Requests alarm permission on first use. Anything other than authorized is refused.
    private func alarmsAllowed() async -> Bool {
        var state = AlarmManager.shared.authorizationState
        if state == .notDetermined {
            state = (try? await AlarmManager.shared.requestAuthorization()) ?? state
        }
        return state == .authorized
    }

    private func alarmAttributes(title: String) -> AlarmAttributes<GlassBridgeAlarmMetadata> {
        let stop = AlarmButton(text: "Stop", textColor: .white, systemImageName: "stop.circle")
        let alert = AlarmPresentation.Alert(title: LocalizedStringResource(stringLiteral: title), stopButton: stop)
        return AlarmAttributes(presentation: AlarmPresentation(alert: alert), tintColor: .blue)
    }

    private func topViewController() -> UIViewController? {
        let window = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first(where: \.isKeyWindow)
        var top = window?.rootViewController
        while let presented = top?.presentedViewController {
            top = presented
        }
        return top
    }

    private static let alarmsDenied = "Allow alarms for GlassBridge in Settings"

    private static func describe(_ error: ActionError) -> String {
        switch error {
        case .unknownAction(let name): "unknown action \(name)"
        case .invalid(let field): "invalid \(field)"
        }
    }
}

/// The action as it travels inside a pending notification's userInfo.
private struct StoredAction: Codable {
    let id: String
    let name: String
    let args: [String: JSONValue]
}

private enum ActionFailure: LocalizedError {
    case noTorch

    var errorDescription: String? {
        switch self {
        case .noTorch: "This iPhone has no flashlight."
        }
    }
}

private struct GlassBridgeAlarmMetadata: AlarmMetadata {}

@MainActor
private final class MessageComposeDelegate: NSObject, @preconcurrency MFMessageComposeViewControllerDelegate {
    func messageComposeViewController(_ controller: MFMessageComposeViewController, didFinishWith result: MessageComposeResult) {
        controller.dismiss(animated: true)
    }
}
