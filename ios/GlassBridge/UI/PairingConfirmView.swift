import GlassBridgeKit
import SwiftUI
import UIKit

struct PairingConfirmView: View {
    let info: PairingInfo
    let onPair: (String) async throws -> Void
    let onCancel: () -> Void

    @State private var deviceName = UIDevice.current.name
    @State private var working = false
    @State private var errorText: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Computer addresses") {
                    ForEach(info.addresses, id: \.self) { address in
                        Text(address)
                    }
                }
                Section("This iPhone") {
                    TextField("Device name", text: $deviceName)
                }
                if let errorText {
                    Section {
                        Text(errorText).foregroundStyle(.red)
                    }
                }
                Section {
                    Button("Pair", action: pair).disabled(working)
                    Button("Cancel", role: .cancel, action: onCancel)
                }
            }
            .navigationTitle("Pair computer")
        }
    }

    private func pair() {
        working = true
        errorText = nil
        Task {
            defer { working = false }
            do {
                try await onPair(deviceName)
            } catch let failure as PairingFailure {
                errorText = failure.message
            } catch {
                errorText = "Pairing failed: \(error.localizedDescription)"
            }
        }
    }
}
