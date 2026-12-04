import AVFoundation
import AlarmKit
import MediaPlayer
import Speech
import SwiftUI
import UserNotifications

/// One permission GlassBridge asks for during onboarding.
enum Permission: CaseIterable, Identifiable {
    case microphone
    case speech
    case notifications
    case appleMusic
    case alarms
    case camera

    var id: Self { self }

    var name: String {
        switch self {
        case .microphone: "Microphone"
        case .speech: "Speech recognition"
        case .notifications: "Notifications"
        case .appleMusic: "Apple Music"
        case .alarms: "Alarms and timers"
        case .camera: "Camera"
        }
    }

    func request() async -> Bool {
        switch self {
        case .microphone:
            await AVAudioApplication.requestRecordPermission()
        case .speech:
            await withCheckedContinuation { continuation in
                SFSpeechRecognizer.requestAuthorization { status in
                    continuation.resume(returning: status == .authorized)
                }
            }
        case .notifications:
            (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
        case .appleMusic:
            await withCheckedContinuation { continuation in
                MPMediaLibrary.requestAuthorization { status in
                    continuation.resume(returning: status == .authorized)
                }
            }
        case .alarms:
            (try? await AlarmManager.shared.requestAuthorization()) == .authorized
        case .camera:
            await AVCaptureDevice.requestAccess(for: .video)
        }
    }
}

struct OnboardingView: View {
    struct Grant: Identifiable {
        let permission: Permission
        let granted: Bool
        var id: Permission { permission }
    }

    let onDone: () -> Void
    @State private var grants: [Grant] = []
    @State private var requesting = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("GlassBridge uses these permissions to hear you, speak replies, and set alarms and timers.")
                }
                Section {
                    Button("Grant permissions") {
                        Task { await requestAll() }
                    }
                    .disabled(requesting)
                }
                if !grants.isEmpty {
                    Section("Results") {
                        ForEach(grants) { grant in
                            LabeledContent(grant.permission.name, value: grant.granted ? "Granted" : "Not granted")
                        }
                    }
                }
            }
            .navigationTitle("Welcome")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", action: onDone)
                }
            }
        }
    }

    private func requestAll() async {
        requesting = true
        defer { requesting = false }
        var results: [Grant] = []
        for permission in Permission.allCases {
            results.append(Grant(permission: permission, granted: await permission.request()))
        }
        grants = results
    }
}
