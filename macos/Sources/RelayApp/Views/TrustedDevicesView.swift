import SwiftUI

struct TrustedDevicesView: View {
    @ObservedObject var trustStore: TrustStore
    @State private var deviceToRevoke: TrustedDevice?
    @State private var showRevokeConfirmation = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if trustStore.trustedDevices.isEmpty {
                emptyState
            } else {
                deviceList
            }
        }
        .alert("Revoke Trust", isPresented: $showRevokeConfirmation, presenting: deviceToRevoke) { device in
            Button("Cancel", role: .cancel) {}
            Button("Revoke", role: .destructive) {
                trustStore.removeTrustedDevice(id: device.id)
            }
        } message: { device in
            Text("Are you sure you want to revoke trust for \"\(device.name)\"? You will need to pair again to connect.")
        }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "person.2.slash")
                .font(.system(size: 32))
                .foregroundStyle(.secondary)

            Text("No Trusted Devices")
                .font(.headline)

            Text("Pair with another device to establish a trusted connection.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
    }

    private var deviceList: some View {
        List {
            ForEach(trustStore.trustedDevices) { device in
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Image(systemName: platformIcon(for: device.platform))
                                .foregroundStyle(.tint)

                            Text(device.name)
                                .font(.body)
                                .fontWeight(.medium)
                        }

                        Text("Paired \(device.pairedAtFormatted)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    Button {
                        deviceToRevoke = device
                        showRevokeConfirmation = true
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("Revoke trust for this device")
                }
                .padding(.vertical, 4)
            }
        }
    }

    private func platformIcon(for platform: String) -> String {
        switch platform {
        case "macos": return "desktopcomputer"
        case "ios": return "iphone"
        case "android": return "candybarphone"
        case "web": return "globe"
        default: return "questionmark.circle"
        }
    }
}
