# Relay for macOS — v1.0.0 Release Notes

## Overview

Relay is a zero-cloud, local-network-only system for file transfer, screen casting, and synced subtitles. This is the macOS native app built with Swift, SwiftUI, and Apple frameworks.

## System Requirements

- macOS 13.0 (Ventura) or later
- Apple Silicon or Intel Mac
- WiFi network for device discovery and transfer

## Required Permissions

- **Screen Recording** — For screen capture and casting (System Settings > Privacy & Security > Screen Recording)
- **Local Network** — For mDNS device discovery (granted automatically on first use)
- **Microphone** — For live speech-to-text subtitles (optional, requested when enabling transcription)
- **Notifications** — For transfer and cast alerts (optional)

## Features

### Discovery (Phase 1-2)
- Automatic mDNS/Bonjour device discovery via `_relay._tcp` service
- TXT record metadata with device name, platform, capabilities, protocol version
- Live device list with platform icons and connection status
- Stale device cleanup (30s timeout)

### Security (Phase 3)
- ECDSA P-256 keypair generation stored in macOS Keychain
- Self-signed X.509 certificates via manual DER encoding
- 6-digit confirmation code: `SHA-256(sorted(pubkey_a, pubkey_b))[0..3] % 1_000_000`
- Persistent trust store with add/remove/verify operations
- Pairing handshake state machine with 60s timeout

### File Transfer (Phase 4)
- 1MB chunked transfer with per-chunk SHA-256 verification
- Whole-file SHA-256 hash verification on assembly
- Resumable transfers with persistent resume state
- Drag-and-drop file sending onto device list
- Transfer progress with speed and ETA display
- Transfer history with relative timestamps

### Screen Capture (Phase 5)
- ScreenCaptureKit-based capture (full display and single window)
- 30fps/60fps configurable frame rate
- Permission handling with System Settings redirect
- NV12 pixel format for hardware encoder input

### Hardware Encoding (Phase 6)
- VideoToolbox VTCompressionSession for H.264 encoding
- Hardware acceleration detection and reporting
- Adaptive bitrate (500 Kbps – 10 Mbps)
- Low-latency configuration: no B-frames, 2s GOP, realtime priority
- Encode time stats tracking

### Cast Pipeline (Phase 7)
- WebSocket-based signaling client with auto-reconnect
- PeerConnection protocol abstraction for WebRTC integration
- Cast sender with encoded frame forwarding
- Cast receiver with incoming session management
- WebRTC data channel for subtitle transport

### Subtitles (Phase 8)
- Apple Speech framework for on-device speech-to-text
- SRT and VTT subtitle file parsing
- Timed cue transport over data channel
- Caption overlay with semi-transparent background
- Configurable font size, position, background opacity
- Multi-language support

### UI Polish (Phase 9)
- Menu bar extra with live device count and quick actions
- macOS notifications for transfers and cast events
- Keyboard shortcuts (Cmd+R refresh, Cmd+Shift+K toggle capture)
- Settings window with General, Network, Capture, and About tabs
- Sleep/wake reconnection via NSWorkspace notifications
- Login item support via ServiceManagement

### Security & Hardening (Phase 10)
- Built-in security audit with 10 automated checks
- Security audit view in the app UI
- Release build script with test and audit gates
- No plaintext fallback — TLS required for all data transport

## Architecture

```
RelayApp/
├── App/                    # App lifecycle, notifications, shortcuts, security audit
├── Capture/                # ScreenCaptureKit, VideoToolbox H.264 encoder
├── Cast/                   # Signaling client, WebRTC abstraction, sender/receiver
├── Models/                 # DiscoveryManager
├── Network/                # Bonjour advertiser and browser
├── Security/               # KeyManager, PairingHandshake, TrustStore
├── Subtitles/              # SpeechTranscriber, SRT/VTT loader, CueTransport
├── Transfer/               # ChunkWriter, ResumeState, TransferManager
└── Views/                  # SwiftUI views for all features
```

## Known Limitations

- WebRTC peer connection requires a local signaling server (not bundled in this release)
- Screen capture requires explicit user permission grant in System Settings
- DRM-protected content is intentionally out of scope
- Code signing and notarization require an Apple Developer ID certificate
- Cast receiver video rendering uses placeholder UI (actual WebRTC video track rendering requires libwebrtc framework integration)

## Build

```bash
# Debug build
swift build

# Release build
./release.sh build

# Run tests
./release.sh test

# Full release (build + test + audit + package)
./release.sh all
```
