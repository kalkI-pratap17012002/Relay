import SwiftUI
import RelayShared

struct PairingSheet: View {
    @ObservedObject var handshake: PairingHandshake
    let deviceName: String
    let onAccept: () -> Void
    let onReject: () -> Void

    var body: some View {
        VStack(spacing: 20) {
            headerSection

            switch handshake.state {
            case .waitingForPeer:
                waitingView
            case .showingCode(let code):
                codeView(code)
            case .confirmed:
                confirmedView
            case .rejected:
                rejectedView
            case .failed(let message):
                failedView(message)
            case .idle:
                EmptyView()
            }
        }
        .padding(30)
        .frame(width: 360)
    }

    private var headerSection: some View {
        VStack(spacing: 8) {
            Image(systemName: "lock.shield")
                .font(.system(size: 40))
                .foregroundStyle(.tint)

            Text("Pair with \(deviceName)")
                .font(.title2)
                .fontWeight(.semibold)
        }
    }

    private var waitingView: some View {
        VStack(spacing: 12) {
            ProgressView()
                .controlSize(.large)

            Text("Waiting for the other device...")
                .foregroundStyle(.secondary)

            Button("Cancel") {
                onReject()
            }
            .buttonStyle(.bordered)
        }
    }

    private func codeView(_ code: String) -> some View {
        VStack(spacing: 16) {
            Text("Confirm this code matches on both devices:")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            HStack(spacing: 8) {
                ForEach(Array(code.enumerated()), id: \.offset) { _, digit in
                    Text(String(digit))
                        .font(.system(size: 36, weight: .bold, design: .monospaced))
                        .frame(width: 44, height: 56)
                        .background(.quaternary)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                }
            }

            HStack(spacing: 12) {
                Button("Reject") {
                    onReject()
                }
                .buttonStyle(.bordered)
                .controlSize(.large)

                Button("Accept") {
                    onAccept()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            }
            .padding(.top, 8)

            Text("This code will expire in \(handshake.timeoutSeconds) seconds")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
    }

    private var confirmedView: some View {
        VStack(spacing: 12) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 48))
                .foregroundStyle(.green)

            Text("Paired successfully!")
                .font(.headline)
        }
    }

    private var rejectedView: some View {
        VStack(spacing: 12) {
            Image(systemName: "xmark.circle.fill")
                .font(.system(size: 48))
                .foregroundStyle(.red)

            Text("Pairing rejected")
                .font(.headline)
        }
    }

    private func failedView(_ message: String) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 48))
                .foregroundStyle(.orange)

            Text("Pairing failed")
                .font(.headline)

            Text(message)
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
    }
}
