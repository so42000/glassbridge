import Foundation
import SwiftUI

struct SettingsView: View {
    let model: AppModel

    @AppStorage("allowServerSpeech") private var allowServerSpeech = false
    @State private var addressText = ""
    @State private var errorText: String?

    var body: some View {
        Form {
            Section("Paired computer") {
                if let host = model.pairedHost {
                    LabeledContent("Name", value: host.computerName ?? "Unknown")
                    TextField("Addresses, comma separated", text: $addressText)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button("Save addresses", action: saveAddresses)
                    Button("Unpair", role: .destructive, action: unpair)
                } else {
                    Text("Not paired")
                }
            }
            Section {
                Toggle("Allow Apple server speech recognition", isOn: $allowServerSpeech)
            }
            Section("Glasses") {
                LabeledContent("Registration", value: model.glasses.registration)
                LabeledContent("Session", value: model.glasses.sessionState)
                LabeledContent("Input", value: inputLabel)
                if model.glasses.inputMode == .pauseFallback {
                    Text("Glasses double-tap isn't available; single-tap the glasses to talk.")
                }
                if let notice = model.glasses.notice {
                    Text(notice).foregroundStyle(.red)
                }
                Button("Register glasses") { model.glasses.register() }
                Button("Unregister glasses", role: .destructive) { model.glasses.unregister() }
                Button("Reconnect glasses") { model.glasses.reconnect() }
            }
            if let errorText {
                Section {
                    Text(errorText).foregroundStyle(.red)
                }
            }
        }
        .navigationTitle("Settings")
        .onAppear {
            addressText = model.pairedHost?.addresses.joined(separator: ", ") ?? ""
        }
    }

    private var inputLabel: String {
        switch model.glasses.inputMode {
        case .inputs: "Double-tap"
        case .pauseFallback: "Single-tap fallback"
        case .unavailable: "Unavailable"
        }
    }

    private func saveAddresses() {
        let addresses = addressText
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard !addresses.isEmpty else {
            errorText = "Enter at least one address."
            return
        }
        do {
            try model.updateAddresses(addresses)
            errorText = nil
        } catch {
            errorText = "Could not save addresses: \(error.localizedDescription)"
        }
    }

    private func unpair() {
        do {
            try model.unpair()
            errorText = nil
        } catch {
            errorText = "Could not unpair: \(error.localizedDescription)"
        }
    }
}
