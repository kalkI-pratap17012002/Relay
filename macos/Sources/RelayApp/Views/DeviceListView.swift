import SwiftUI
import RelayShared

struct DeviceListView: View {
    @ObservedObject var discoveryManager: DiscoveryManager

    var body: some View {
        List(selection: $discoveryManager.selectedDeviceId) {
            if discoveryManager.devices.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "wifi.exclamationmark")
                        .font(.system(size: 32))
                        .foregroundStyle(.secondary)
                    Text("No Devices Found")
                        .font(.headline)
                    Text("Make sure other Relay devices are on the same WiFi network.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 40)
                .listRowSeparator(.hidden)
            } else {
                ForEach(discoveryManager.devices) { device in
                    DeviceRow(device: device)
                        .tag(device.id)
                }
            }
        }
        .listStyle(.sidebar)
        .navigationTitle("Devices")
    }
}

struct DeviceRow: View {
    let device: DiscoveredDevice

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: platformIcon(device.platform))
                .font(.title3)
                .foregroundStyle(.tint)
                .frame(width: 24)

            VStack(alignment: .leading, spacing: 2) {
                Text(device.name)
                    .font(.body)
                    .lineLimit(1)

                Text(device.platform.rawValue.capitalized)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Circle()
                .fill(.green)
                .frame(width: 8, height: 8)
        }
        .padding(.vertical, 4)
    }
}
