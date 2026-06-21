import SwiftUI

struct CastReceiverView: View {
    @ObservedObject var castReceiver: CastReceiver
    @ObservedObject var cueTransport: CueTransport

    var body: some View {
        ZStack {
            Color.black

            if castReceiver.state == .receiving {
                videoPlaceholder
            } else if castReceiver.state == .incomingRequest {
                incomingRequestOverlay
            } else {
                idleView
            }

            VStack {
                Spacer()
                CaptionOverlayView(cues: cueTransport.activeCues)
            }

            if castReceiver.state == .receiving {
                VStack {
                    HStack {
                        Spacer()
                        receiverControls
                    }
                    Spacer()
                }
            }
        }
    }

    private var videoPlaceholder: some View {
        VStack(spacing: 8) {
            Image(systemName: "play.rectangle.fill")
                .font(.system(size: 64))
                .foregroundStyle(.white.opacity(0.3))

            if let info = castReceiver.sessionInfo {
                Text("Receiving from \(info.senderDeviceName)")
                    .foregroundStyle(.white.opacity(0.7))
            }

            Text("\(castReceiver.framesReceived) frames received")
                .font(.caption)
                .foregroundStyle(.white.opacity(0.5))

            Text(formatDuration(castReceiver.receiveDuration))
                .font(.caption2)
                .foregroundStyle(.white.opacity(0.4))
        }
    }

    private var incomingRequestOverlay: some View {
        VStack(spacing: 16) {
            Image(systemName: "tv.inset.filled")
                .font(.system(size: 48))
                .foregroundStyle(.white)

            if let info = castReceiver.sessionInfo {
                Text("\(info.senderDeviceName) wants to cast their screen")
                    .font(.title3)
                    .foregroundStyle(.white)
            }

            HStack(spacing: 12) {
                Button("Accept") {
                    // Would create PeerConnection and call acceptCast
                }
                .buttonStyle(.borderedProminent)

                Button("Reject") {
                    castReceiver.rejectCast()
                }
                .buttonStyle(.bordered)
                .foregroundStyle(.white)
            }
        }
        .padding(32)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
    }

    private var idleView: some View {
        VStack(spacing: 12) {
            Image(systemName: "tv")
                .font(.system(size: 48))
                .foregroundStyle(.white.opacity(0.3))
            Text("Waiting for incoming cast...")
                .foregroundStyle(.white.opacity(0.5))
        }
    }

    private var receiverControls: some View {
        HStack(spacing: 8) {
            Button {
                castReceiver.stopReceiving()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.title2)
                    .foregroundStyle(.white.opacity(0.7))
            }
            .buttonStyle(.plain)

            Text(formatDuration(castReceiver.receiveDuration))
                .font(.caption)
                .foregroundStyle(.white.opacity(0.6))
                .monospacedDigit()
        }
        .padding(12)
    }

    private func formatDuration(_ duration: TimeInterval) -> String {
        let minutes = Int(duration) / 60
        let seconds = Int(duration) % 60
        return String(format: "%d:%02d", minutes, seconds)
    }
}
