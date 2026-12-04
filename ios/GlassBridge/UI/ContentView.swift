import SwiftUI

struct ContentView: View {
    let model: AppModel
    @State private var showOnboarding = !UserDefaults.standard.bool(forKey: "onboarded")

    var body: some View {
        NavigationStack {
            List {
                Section("Status") {
                    LabeledContent("Glasses", value: model.wearablesError ?? "Not connected")
                    LabeledContent("Computer", value: computerStatus)
                }
                Section("Assistant") {
                    Toggle("Assistant", isOn: Binding(
                        get: { model.assistant.isEnabled },
                        set: { model.setAssistantEnabled($0) }
                    ))
                    Button("Talk") {
                        model.assistant.trigger()
                    }
                    .disabled(!model.assistant.isEnabled)
                }
                if !model.assistant.state.pending.isEmpty {
                    Section("Approvals") {
                        ForEach(model.assistant.state.pending, id: \.requestId) { request in
                            VStack(alignment: .leading, spacing: 8) {
                                Text(request.toolName).font(.headline)
                                Text(request.description)
                                Text(request.inputPreview)
                                    .font(.caption.monospaced())
                                    .lineLimit(6)
                                    .foregroundStyle(.secondary)
                                HStack {
                                    Button("Approve") {
                                        model.assistant.answer(request.requestId, allow: true)
                                    }
                                    .buttonStyle(.bordered)
                                    Button("Deny", role: .destructive) {
                                        model.assistant.answer(request.requestId, allow: false)
                                    }
                                    .buttonStyle(.bordered)
                                }
                            }
                        }
                    }
                }
                if let errorMessage = model.errorMessage {
                    Section {
                        Text(errorMessage).foregroundStyle(.red)
                    }
                }
                Section("Transcript") {
                    if model.assistant.transcript.isEmpty {
                        Text("No messages yet").foregroundStyle(.secondary)
                    }
                    ForEach(model.assistant.transcript) { entry in
                        Text(entry.text)
                            .foregroundStyle(entry.speaker == .error ? Color.red : Color.primary)
                    }
                }
            }
            .navigationTitle("GlassBridge")
            .sheet(isPresented: $showOnboarding) {
                OnboardingView {
                    UserDefaults.standard.set(true, forKey: "onboarded")
                    showOnboarding = false
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink {
                        SettingsView(model: model)
                    } label: {
                        Label("Settings", systemImage: "gearshape")
                    }
                }
            }
        }
        .sheet(isPresented: pairingBinding) {
            if let info = model.pendingPairing {
                PairingConfirmView(
                    info: info,
                    onPair: { deviceName in try await model.pair(info, deviceName: deviceName) },
                    onCancel: { model.cancelPairing() }
                )
            }
        }
    }

    private var computerStatus: String {
        switch model.bridge.state {
        case .disconnected: model.pairedHost == nil ? "Not paired" : "Disconnected"
        case .connecting: "Connecting…"
        case .connected(let computerName): "Connected (\(computerName))"
        }
    }

    private var pairingBinding: Binding<Bool> {
        Binding(
            get: { model.pendingPairing != nil },
            set: { isPresented in
                if !isPresented { model.cancelPairing() }
            }
        )
    }
}
