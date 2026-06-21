import SwiftUI
import ScreenCaptureKit

struct CapturePreviewView: View {
    @ObservedObject var screenCapture: ScreenCapture
    @ObservedObject var encodePipeline: EncodePipeline
    @State private var selectedDisplay: SCDisplay?
    @State private var selectedWindow: SCWindow?
    @State private var captureMode: CaptureMode = .fullDisplay
    @State private var showsCursor = true
    @State private var frameRateOption = 30

    var body: some View {
        VStack(spacing: 0) {
            if !screenCapture.permissionGranted {
                permissionView
            } else {
                captureControlsView
            }
        }
    }

    private var permissionView: some View {
        VStack(spacing: 16) {
            Image(systemName: "rectangle.dashed.badge.record")
                .font(.system(size: 48))
                .foregroundStyle(.secondary)

            Text("Screen Recording Permission Required")
                .font(.title2)

            Text("Open System Settings > Privacy & Security > Screen Recording to grant access.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)

            Button("Check Permission") {
                Task { await screenCapture.checkPermission() }
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(32)
    }

    private var captureControlsView: some View {
        VStack(spacing: 16) {
            HStack {
                Text("Screen Capture")
                    .font(.headline)
                Spacer()
                statusIndicator
            }

            GroupBox {
                VStack(alignment: .leading, spacing: 12) {
                    Picker("Mode", selection: $captureMode) {
                        ForEach(CaptureMode.allCases, id: \.self) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)

                    if captureMode == .fullDisplay {
                        displayPicker
                    } else {
                        windowPicker
                    }

                    HStack {
                        Picker("Frame Rate", selection: $frameRateOption) {
                            Text("30 fps").tag(30)
                            Text("60 fps").tag(60)
                        }
                        .frame(width: 180)

                        Toggle("Show Cursor", isOn: $showsCursor)
                    }
                }
                .padding(4)
            }

            captureButtons

            if screenCapture.isCapturing || encodePipeline.isRunning {
                statsView
            }

            if let error = screenCapture.captureError {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
        .padding()
        .task {
            await screenCapture.checkPermission()
        }
    }

    @ViewBuilder
    private var displayPicker: some View {
        if screenCapture.availableDisplays.isEmpty {
            Text("No displays found")
                .foregroundStyle(.secondary)
        } else {
            Picker("Display", selection: $selectedDisplay) {
                Text("Main Display").tag(nil as SCDisplay?)
                ForEach(screenCapture.availableDisplays, id: \.displayID) { display in
                    Text("Display \(display.displayID) (\(display.width)x\(display.height))")
                        .tag(display as SCDisplay?)
                }
            }
        }
    }

    @ViewBuilder
    private var windowPicker: some View {
        if screenCapture.availableWindows.isEmpty {
            Text("No windows found")
                .foregroundStyle(.secondary)
        } else {
            Picker("Window", selection: $selectedWindow) {
                Text("Select a window...").tag(nil as SCWindow?)
                ForEach(screenCapture.availableWindows, id: \.windowID) { window in
                    Text("\(window.owningApplication?.applicationName ?? "Unknown") — \(window.title ?? "Untitled")")
                        .tag(window as SCWindow?)
                }
            }
        }
    }

    private var captureButtons: some View {
        HStack(spacing: 12) {
            if screenCapture.isCapturing {
                Button("Stop Capture") {
                    screenCapture.stopCapture()
                    encodePipeline.stop()
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
            } else {
                Button("Start Capture") {
                    startCapture()
                }
                .buttonStyle(.borderedProminent)
                .disabled(captureMode == .singleWindow && selectedWindow == nil)

                Button {
                    Task { await screenCapture.refreshContent() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
            }
        }
    }

    private var statusIndicator: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(screenCapture.isCapturing ? .green : .secondary)
                .frame(width: 8, height: 8)
            Text(screenCapture.isCapturing ? "Capturing" : "Idle")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var statsView: some View {
        GroupBox("Stats") {
            VStack(alignment: .leading, spacing: 6) {
                LabeledContent("Frame Rate", value: String(format: "%.1f fps", screenCapture.currentFrameRate))
                if encodePipeline.isRunning {
                    LabeledContent("Encoder", value: encodePipeline.encoderName)
                    LabeledContent("HW Accelerated", value: encodePipeline.isHardwareAccelerated ? "Yes" : "No")
                    LabeledContent("Encode Time", value: String(format: "%.1f ms", encodePipeline.averageEncodeTimeMs))
                    LabeledContent("Bit Rate", value: formatBitRate(encodePipeline.currentBitRate))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(4)
        }
    }

    private func startCapture() {
        let config = CaptureConfiguration(
            width: 1920,
            height: 1080,
            frameRate: frameRateOption,
            showsCursor: showsCursor,
            captureMode: captureMode
        )

        Task {
            await screenCapture.startCapture(
                display: selectedDisplay,
                window: selectedWindow,
                config: config
            )
        }
    }

    private func formatBitRate(_ bitRate: Int32) -> String {
        if bitRate >= 1_000_000 {
            return String(format: "%.1f Mbps", Double(bitRate) / 1_000_000.0)
        } else {
            return String(format: "%d kbps", bitRate / 1000)
        }
    }
}
