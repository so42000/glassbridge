import SwiftUI

struct ContentView: View {
    let model: AppModel

    var body: some View {
        NavigationStack {
            List {
                Section("Status") {
                    LabeledContent("Glasses", value: model.wearablesError ?? "Not connected")
                    LabeledContent("Computer", value: computerStatus)
                }
                if let errorMessage = model.errorMessage {
                    Section {
                        Text(errorMessage).foregroundStyle(.red)
                    }
                }
                Section("Transcript") {
                    if model.transcript.isEmpty {
                        Text("No messages yet").foregroundStyle(.secondary)
                    }
                    ForEach(model.transcript) { entry in
                        Text(entry.text)
                            .foregroundStyle(entry.speaker == .error ? Color.red : Color.primary)
                    }
                }
            }
            .navigationTitle("GlassBridge")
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
