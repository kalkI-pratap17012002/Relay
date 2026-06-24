# Cross-Platform Transfer + Cast Suite — Production Build Plan

**Project codename:** Relay
**Author:** Ayush Kumar
**Target:** Production-grade, real-life-usable, demo-ready, resume-defensible system
**Built for:** Claude Code, phased autonomous execution with test gates

**Scope note:** This plan covers four separate, real applications — native macOS (Apple Silicon), native iOS, native Android, and a Web app — sharing a common discovery/transfer/cast protocol. It does **not** cover bypassing OS-level recording protections (`FLAG_SECURE`, DRM-protected surfaces) — those exist to protect either copyrighted content or sensitive user data, and circumventing them is out of scope by design, not oversight. Standard, non-protected screen content (your own desktop, documents, non-DRM apps) is fully covered.

---

## 0. Project Thesis (read this first, every phase)

Relay is a zero-cloud, local-network-only system that lets you:
1. **Transfer** files between Mac, iPhone, Android, and a browser — automatic discovery, no typing IPs, no pairing codes.
2. **Cast** a screen from any one device to any other, live, over local WiFi, with sub-200ms glass-to-glass latency.
3. **Stream synced subtitles/captions alongside the cast** — either from a live on-device speech-to-text pipeline, or from a user-supplied subtitle file — visible on the receiving device regardless of platform.

**The headline numbers that matter, end to end:**
- Discovery-to-visible time (how fast a new device appears in the device list)
- Glass-to-glass cast latency (frame leaves source screen → appears on receiving screen)
- Sustained transfer throughput on real local WiFi
- Subtitle sync drift (how far captions drift from audio over a 10-minute session)

**Non-negotiable engineering principles for every phase:**
- Every platform implements the **same wire protocol** — define it once in Phase 1, never let one platform's app silently diverge from spec.
- TLS on every connection, even on local WiFi. No plaintext transfer, ever — this is the difference between a real system and a demo toy.
- No cloud dependency anywhere in the core flow. If a phase introduces an external service, it must be optional and clearly marked as such (e.g., an internet STUN server fallback for WebRTC NAT traversal is fine; a cloud relay for the actual file/video data is not).
- Each native app should feel native — no shared cross-platform UI framework. Swift/SwiftUI for Apple platforms, Kotlin/Jetpack Compose for Android, a real web framework for the browser app.

---

## Recommended Stack (lock this in before Phase 1)

| Component | Technology | Why |
|---|---|---|
| Discovery | mDNS/Bonjour (native on macOS/iOS), Android NSD (built on mDNS), `mdns-js`/WebRTC signaling fallback for the web app | mDNS is the actual common ground across Apple and Android; the web app can't do raw mDNS in-browser, so it needs a tiny local signaling/discovery bridge (see Phase 2) |
| Transfer protocol | Custom protocol over TLS (mutual cert pinning generated at first pairing), chunked + checksummed + resumable | Resumability and integrity checking are the "not a toy" tell — see Phase 3 |
| Capture (macOS) | **ScreenCaptureKit** | Apple's modern capture API, hardware-accelerated |
| Capture (iOS) | **ReplayKit** (Broadcast Upload Extension for full-screen, in-app `RPScreenRecorder` for in-app) | Standard, App-Store-legitimate iOS screen capture |
| Capture (Android) | **MediaProjection API** | Standard Android screen capture, requires user consent prompt (by design — this is the legitimate permission flow, not something to bypass) |
| Encode | VideoToolbox (Apple, hardware H.264/HEVC), MediaCodec (Android, hardware H.264) | Software encoding will never hit usable cast latency |
| Cast transport | **WebRTC** (libwebrtc on native, native WebRTC API in browser) | Built-in jitter buffering, packet-loss recovery, adaptive bitrate — this is what makes a cast look smooth instead of stuttery, and it's the one library that's genuinely cross-platform (Apple, Android, and browser all have first-class WebRTC support) |
| Signaling (for WebRTC handshake) | A tiny local-only signaling server (Go or Node), auto-discovered via mDNS, running on whichever device initiates | Needed because WebRTC needs an out-of-band channel to exchange SDP/ICE candidates before the peer connection exists |
| Subtitle pipeline | On-device speech-to-text: Apple `Speech` framework (macOS/iOS), Android `SpeechRecognizer`, or a shared on-device Whisper.cpp model for consistency across platforms; transport as a WebRTC data channel carrying WebVTT-style timed cues | Keeps captions fully offline and platform-native where possible, with Whisper.cpp as the cross-platform fallback for consistent behavior |
| Web app | React + native browser WebRTC API + a lightweight Go/Node backend for signaling and file relay over local network | No Electron — a real browser app is the more interesting/harder engineering target and works on any device with a browser |

---

## Phase 1 — Protocol Design & Repo Architecture

**Goal:** Define the contract every platform must implement, before writing a single line of platform code.

**Tasks:**
1. Write the formal wire protocol spec: device discovery payload format, pairing/trust handshake, file-transfer message framing (chunk size, checksum algorithm, resume-offset semantics), WebRTC signaling message schema, subtitle cue message schema.
2. Decide and document the trust model: first-contact pairing (e.g., on-screen confirmation code shown on both devices, confirmed by the user once) generates a long-lived certificate/keypair per device-pair, used for all future TLS connections without re-pairing.
3. Set up the repo as a monorepo with four top-level app directories (`/macos`, `/ios`, `/android`, `/web`) plus a `/protocol` directory containing the spec as the single source of truth (e.g., Protobuf `.proto` files generating types for all four platforms).
4. Stand up the signaling server skeleton (`/signaling`) — this is shared infrastructure, not platform-specific.

**Deliverables:**
- `/common/protocol/relay.proto` (or equivalent schema files)
- `/common/protocol/SPEC.md` — human-readable protocol documentation
- `/signaling/main.go` (or Node) — skeleton server with mDNS self-announcement
- Repo scaffolding for all four app directories with placeholder "hello world" builds

**Test Gate:**
- [ ] Protobuf (or chosen schema) compiles to valid types for Swift, Kotlin, and TypeScript with no manual patching
- [ ] Signaling server starts, announces itself via mDNS, and is discoverable via `dns-sd`/`avahi-browse` from another machine on the same network
- [ ] All four placeholder apps build successfully on their respective toolchains (Xcode for macOS/iOS, Android Studio/Gradle for Android, `npm run build` for web)

---

## Phase 2 — Cross-Platform Discovery

**Goal:** Any device on the same WiFi network sees every other Relay device automatically, with zero manual entry.

**Tasks:**
1. macOS/iOS: implement Bonjour service advertisement and browsing (`NWBrowser`/`NetServiceBrowser`) for a custom service type (e.g., `_relay._tcp`).
2. Android: implement the equivalent using `NsdManager`, advertising and discovering the same service type (NSD is mDNS-compatible, so a correctly implemented Android app should see Apple devices and vice versa).
3. Web app: since browsers can't do raw mDNS, the signaling server (Phase 1) maintains a live registry of announced devices (populated by the native apps registering with it) and the web app polls/subscribes to this registry over a local WebSocket.
4. Build the pairing UI on each platform: device list, tap-to-pair, on-screen confirmation code matching.

**Deliverables:**
- `/macos/Discovery.swift`, `/ios/Discovery.swift` (likely shareable as a Swift package)
- `/android/discovery/NsdDiscovery.kt`
- `/web/src/discovery/registry-client.ts`
- Pairing UI on all four platforms

**Test Gate:**
- [ ] A macOS app and an Android app on the same WiFi network see each other in their device lists within 5 seconds of both being open, with no manual input
- [ ] An iOS device and the web app (via the signaling registry) see each other within the same time bound
- [ ] Pairing flow completes successfully between every platform pair (6 total pairs: macOS↔iOS, macOS↔Android, macOS↔Web, iOS↔Android, iOS↔Web, Android↔Web) — test and document all 6, not just one
- [ ] Turning off WiFi on one device causes it to disappear from others' lists within a reasonable timeout (no stale "ghost" devices)

---

## Phase 3 — File Transfer Protocol

**Goal:** Real, resumable, integrity-checked file transfer — the foundation that proves this isn't a toy.

**Tasks:**
1. Implement chunked transfer (e.g., 512KB–1MB chunks) with per-chunk SHA-256 checksums and a manifest describing total size, chunk count, and overall file hash.
2. Implement resume: if a transfer is interrupted, the receiver reports its last-confirmed chunk offset on reconnect, and the sender resumes from there rather than restarting.
3. All transfer happens over TLS using the certificate pinned during Phase 1's pairing handshake — no transfer should be possible between unpaired devices.
4. Build the transfer UI on each platform: drag-and-drop or share-sheet integration (native share extensions on Apple/Android, drag-and-drop + file picker on web), progress bar, transfer history.

**Deliverables:**
- `/common/protocol/transfer.proto` additions for resume offsets
- Platform-specific transfer implementations (`TransferManager.swift`, `TransferManager.kt`, `transfer-client.ts`)
- A test harness that simulates network interruption mid-transfer

**Test Gate:**
- [ ] Transfer a 1GB+ file between every platform pair, verify final SHA-256 hash matches on both ends
- [ ] Kill the WiFi connection at a random point mid-transfer (scripted, not by hand) and confirm resume picks up correctly without re-transferring already-confirmed chunks
- [ ] Attempt a transfer between two devices that have not completed pairing — confirm it's rejected at the TLS handshake level, not just a UI-level check
- [ ] Measure and report real sustained throughput in MB/s on your actual WiFi setup for at least one cross-platform pair

---

## Phase 4 — macOS Native App: Capture + Encode

**Goal:** Build the macOS half of the casting pipeline — this is your reference implementation; other platforms will be compared against it.

**Tasks:**
1. Implement screen capture via `ScreenCaptureKit`, supporting full-display and single-window capture modes.
2. Pipe captured frames into `VideoToolbox` for hardware H.264 encoding, tuned for low latency (small GOP size, disable B-frames).
3. Build the macOS app shell (SwiftUI or AppKit): device list (from Phase 2), "Cast to..." picker, local preview of what's being captured before casting starts.
4. Expose the encoded frame stream internally as a feed that Phase 8's WebRTC integration will consume.

**Deliverables:**
- `/macos/Capture/ScreenCapture.swift`
- `/macos/Capture/Encoder.swift`
- `/macos/App/` (SwiftUI shell)

**Test Gate:**
- [ ] Capture and locally preview a live screen feed at a measured, reported frame rate and resolution
- [ ] Confirm hardware encoding is actually being used (verify via Activity Monitor GPU/Media Engine usage, not just assumed) rather than silently falling back to software
- [ ] Capture continues stably for a 30-minute soak test with memory usage logged (no unbounded growth)

---

## Phase 5 — Android Native App: Capture + Encode

**Goal:** Same capability as Phase 4, on Android, using the legitimate user-consent capture flow.

**Tasks:**
1. Implement screen capture via `MediaProjection`, correctly handling the mandatory user-facing consent dialog (this prompt is a deliberate, non-negotiable part of the Android security model — it's not something to engineer around, it's the correct integration point).
2. Pipe captured frames into `MediaCodec` for hardware H.264 encoding with equivalent low-latency tuning to Phase 4.
3. Build the Android app shell (Kotlin + Jetpack Compose): device list, cast target picker, local preview.

**Deliverables:**
- `/android/capture/MediaProjectionCapture.kt`
- `/android/capture/Encoder.kt`
- `/android/app/` (Compose UI)

**Test Gate:**
- [ ] Capture and locally preview a live screen feed with measured frame rate/resolution, consent dialog correctly shown and handled (including the case where the user denies it — app must degrade gracefully, not crash)
- [ ] Confirm hardware encoding via Android GPU profiling tools
- [ ] 30-minute soak test, memory/battery usage logged

---

## Phase 6 — iOS Native App: Capture + Encode

**Goal:** Same capability again, on iOS, via the App-Store-legitimate ReplayKit path.

**Tasks:**
1. Implement a Broadcast Upload Extension using `ReplayKit` for full-device-screen capture (the standard mechanism apps like Discord/Zoom use for iOS screen sharing), plus in-app `RPScreenRecorder` for capturing just the Relay app's own content as a simpler starting point.
2. Pipe frames into `VideoToolbox` (same hardware encoder family as macOS — you should be able to share significant encoder code between the iOS and macOS targets via a shared Swift package).
3. Build the iOS app shell (SwiftUI): device list, cast picker, local preview.

**Deliverables:**
- `/ios/BroadcastExtension/`
- `/ios/Capture/` (sharing code with `/macos/Capture/` where possible via a Swift package)
- `/ios/App/`

**Test Gate:**
- [ ] Full-device screen capture works via the Broadcast Upload Extension, verified by casting the iOS home screen and a couple of ordinary (non-DRM) apps
- [ ] Shared encoder code confirmed actually shared (not duplicated) between iOS and macOS targets
- [ ] 30-minute soak test on a real device (not just simulator — `ReplayKit` behaves differently on simulator)

---

## Phase 7 — Web App: Receiver + Transfer Client

**Goal:** Make the browser a full citizen of the system — both a transfer endpoint and a cast receiver.

**Tasks:**
1. Build the React app's discovery/pairing UI (consuming the signaling server's device registry from Phase 2).
2. Implement file transfer in-browser using the File System Access API for sending and a download flow for receiving, speaking the same chunked protocol from Phase 3.
3. Implement a WebRTC receiver: the browser joins as a WebRTC peer (via the signaling server for handshake) and renders the incoming video stream to a `<video>` element.
4. Build a minimal "send your own browser tab/window" capture path using `getDisplayMedia` so the web app can also be a cast *source*, not just a receiver — this makes the matrix fully symmetric across all four platforms.

**Deliverables:**
- `/web/src/transfer/`
- `/web/src/cast/receiver.ts`
- `/web/src/cast/sender.ts` (via `getDisplayMedia`)

**Test Gate:**
- [ ] Web app appears correctly in native apps' device lists and vice versa
- [ ] File transfer to/from the web app verified with the same hash-matching test as Phase 3
- [ ] Web app successfully receives and displays a live cast from at least one native platform
- [ ] Web app successfully casts its own tab/window to at least one native platform

---

## Phase 8 — Full WebRTC Cast Pipeline Integration

**Goal:** Connect every platform's capture/encode pipeline to every other platform's receiver, through real WebRTC peer connections, across the full 4×4 matrix.

**Tasks:**
1. Wire each native platform's encoded frame stream (Phases 4–6) into a WebRTC peer connection as a video track.
2. Implement the signaling handshake (SDP offer/answer, ICE candidate exchange) through the Phase 1 signaling server for every platform.
3. Tune for adaptive bitrate based on measured local network conditions (WebRTC's built-in congestion control should handle most of this — verify it's actually engaging, don't just assume).
4. Build the receiving-side renderer on each native platform (decode + display) to match the web app's `<video>` element approach.

**Deliverables:**
- WebRTC integration code on all four platforms
- `/test/cast_matrix_test.md` — a test log covering all 12 directional cast pairs (4 platforms × 3 possible receivers each)

**Test Gate:**
- [ ] All 12 directional cast pairs tested and working (this is the actual proof the "cross-platform" claim is real, not assumed)
- [ ] Glass-to-glass latency measured for each pair (timestamp overlay technique: display a live timestamp on the source screen, photograph both screens simultaneously, compute the visible delta) — report all 12 numbers, not an average that hides a bad pair
- [ ] Cast survives a deliberate WiFi signal degradation test (move a device farther from the router mid-cast) without crashing, with visible bitrate adaptation

---

## Phase 9 — Subtitle/Caption Pipeline

**Goal:** Synced captions, generated live or from a file, visible on whichever device is receiving the cast — regardless of platform.

**Tasks:**
1. Implement live on-device speech-to-text on the casting source: native `Speech` framework on Apple platforms, `SpeechRecognizer` on Android, with Whisper.cpp as a cross-platform fallback if you want consistent behavior/accuracy across all three rather than relying on each OS's built-in quality.
2. Define and implement the subtitle cue transport: timed WebVTT-style cues sent over a WebRTC data channel alongside the video track, tagged with presentation timestamps matching the video frame clock.
3. Build a renderer on every receiving platform that overlays cues at the correct time relative to the received video stream.
4. Add support for user-supplied subtitle files (SRT/VTT) as an alternative source — useful when casting pre-recorded content with existing subtitles rather than relying on live transcription.

**Deliverables:**
- `/shared/subtitles/cue_schema.proto`
- Platform-specific speech-to-text integration code
- Renderer overlay component on all four platforms
- `/web/src/subtitles/loader.ts` (SRT/VTT file parsing)

**Test Gate:**
- [ ] Live speech-to-text captions appear on a receiving device within a documented latency of the corresponding audio (report the number — some delay is expected and fine, but it must be measured, not guessed)
- [ ] Caption sync drift measured over a 10-minute continuous cast session — report drift in milliseconds, confirm it stays within an acceptable bound (define your bound, e.g., <500ms, before testing, then report whether you hit it)
- [ ] User-supplied SRT file correctly displays in sync when casting a local video file source
- [ ] Captions render correctly (legible, correctly timed) on all four receiving platforms, not just one

---

## Phase 10 — Production Hardening & Real-Life Usability

**Goal:** Make this something you'd actually keep installed and use, not just something that ran once for a demo.

**Tasks:**
1. Security review: confirm TLS certificate pinning is enforced everywhere (no fallback to plaintext), confirm the pairing handshake can't be replayed or spoofed, confirm the signaling server doesn't leak device info to unpaired/unauthenticated clients.
2. Add reconnection resilience: if the signaling server restarts, or a device sleeps/wakes, the system should re-establish state without requiring the user to re-pair.
3. Battery/performance profiling on mobile (iOS/Android) — screen capture and encoding are expensive; document real battery drain over a 30-minute cast session and note any optimizations made.
4. Packaging: signed macOS app (notarization, since this needs Screen Recording permission, which macOS gates behind Gatekeeper checks for non-notarized apps), proper iOS provisioning for the Broadcast Extension, Android signed APK/AAB, web app deployed to a simple static host or run locally.
5. Final README with architecture diagram, the full Phase 8 latency matrix, the Phase 9 subtitle sync numbers, and a clearly labeled Limitations section (cover what doesn't work yet — e.g., DRM-protected content is explicitly out of scope, by design).
6. Real-life dogfood test: use it for an actual week — transferring real files between your real devices, casting real (non-DRM) content — and fix whatever annoys you in actual use, not just in the test matrix.

**Deliverables:**
- `/docs/ARCHITECTURE.md`
- `/docs/LATENCY_MATRIX.md` (pulled directly from Phase 8 results)
- `/docs/LIMITATIONS.md`
- Signed/notarized builds for macOS and iOS, signed Android build, deployed web build
- `README.md` (final)

**Test Gate (final acceptance):**
- [ ] Clean install of all four apps on devices that have never run them before, full pairing → transfer → cast → subtitle flow completed start to finish with no undocumented manual fixes
- [ ] Security review checklist fully completed and committed to the repo
- [ ] One full week of real personal use completed, with at least 3 concrete fixes/improvements made as a result and documented in the changelog
- [ ] All README numbers cross-checked against actual Phase 8/9 result files

---

## What You Quote on the Resume After This Is Done

Pull these directly from your own Phase 8 and Phase 9 result files:

- Glass-to-glass cast latency, per platform pair, from a real measured matrix (not an average that hides outliers)
- Sustained file transfer throughput on real local WiFi
- Subtitle sync drift over a real extended session
- The fact that you shipped four genuinely separate native/web codebases sharing one protocol — most "cross-platform" student projects fake this with Flutter/React Native and never touch native capture/encode APIs at all; you didn't take that shortcut.

---
---

# Per-App 10-Phase Roadmaps

Each app below has its own self-contained 10-phase build plan. These phases map onto and expand the master phases above — they tell you exactly what to build, in what order, for each platform.

---
---

# macOS App — 10-Phase Roadmap

**Stack:** Swift, SwiftUI/AppKit, ScreenCaptureKit, VideoToolbox, Network.framework, libwebrtc
**Directory:** `/macos`

---

## macOS Phase 1 — Project Scaffold & Build Pipeline

**Goal:** A clean, buildable Xcode project with CI-ready structure.

**Tasks:**
1. Create the Xcode project targeting macOS 13+ (minimum for ScreenCaptureKit maturity), with a SwiftUI app lifecycle.
2. Configure signing & entitlements: Screen Recording (`com.apple.security.screen-capture`), Network (Client & Server), App Sandbox exceptions for local network access.
3. Integrate the shared `/protocol` Protobuf definitions via Swift Package Manager — generate Swift types using `swift-protobuf`.
4. Set up a local SPM package (`RelayShared`) for code that will be shared with the iOS target (encoder wrappers, protocol types, crypto utilities).
5. Add a Makefile or `xcodebuild` script so the app can be built from the command line (needed for CI and for Claude Code to verify builds).

**Deliverables:**
- `/macos/Relay.xcodeproj` (or `.xcworkspace` with SPM)
- `/macos/RelayApp/` — SwiftUI entry point, blank main window
- `/shared/RelayShared/` — SPM package skeleton
- Build script that produces a `.app` bundle from the command line

**Test Gate:**
- [ ] `xcodebuild build` succeeds with zero warnings on a clean checkout
- [ ] Generated Protobuf Swift types compile and are accessible from the app target
- [ ] The `RelayShared` package resolves and links correctly in both macOS and iOS targets
- [ ] App launches and shows a blank window with the correct app name and icon placeholder

---

## macOS Phase 2 — mDNS Discovery & Device List UI

**Goal:** The macOS app advertises itself and discovers other Relay devices on the local network in real time.

**Tasks:**
1. Implement service advertisement using `NWListener` with Bonjour, advertising `_relay._tcp` on a dynamic port, including device metadata (name, platform, capabilities) in the TXT record.
2. Implement service browsing using `NWBrowser` for `_relay._tcp`, maintaining a live list of discovered peers with automatic add/remove as devices appear/disappear.
3. Build the device list UI in SwiftUI: a sidebar or main-area list showing discovered devices with platform icon, name, and connection status. Include a "Refresh" action and a visual indicator when scanning.
4. Handle edge cases: duplicate announcements, stale entries (device disappears without clean de-registration), and the app's own service being filtered out of the browse results.

**Deliverables:**
- `/macos/Network/BonjourAdvertiser.swift`
- `/macos/Network/BonjourBrowser.swift`
- `/macos/Views/DeviceListView.swift`

**Test Gate:**
- [ ] macOS app appears in `dns-sd -B _relay._tcp` output within 2 seconds of launch
- [ ] A second Relay instance (or an iOS/Android device running its discovery) appears in the device list within 5 seconds
- [ ] Killing the remote device causes it to disappear from the list within the mDNS TTL timeout
- [ ] The app's own advertisement does not appear in its own device list

---

## macOS Phase 3 — TLS Pairing & Trust Store

**Goal:** Establish a secure, persistent trust relationship between this Mac and any other Relay device, with no cloud dependency.

**Tasks:**
1. Generate a per-device Ed25519 or ECDSA P-256 keypair and self-signed certificate on first launch, stored in the macOS Keychain.
2. Implement the pairing handshake: when the user selects an unpaired device, both devices display a 6-digit confirmation code (derived from a hash of the exchanged public keys); the user confirms the codes match on both sides; both devices then store each other's certificate as trusted.
3. Build the pairing UI: a modal sheet showing the confirmation code, with Accept/Reject buttons and a timeout.
4. Implement a trust store (Keychain-backed) that persists paired device certificates across app restarts, with the ability to view and revoke trusted devices in a settings panel.

**Deliverables:**
- `/macos/Security/KeyManager.swift`
- `/macos/Security/PairingHandshake.swift`
- `/macos/Security/TrustStore.swift`
- `/macos/Views/PairingSheet.swift`
- `/macos/Views/TrustedDevicesView.swift`

**Test Gate:**
- [ ] Pairing between macOS and one other platform completes successfully, with matching codes displayed on both sides
- [ ] After pairing, the certificate is persisted in Keychain and survives app restart
- [ ] An unpaired device attempting a direct TLS connection is rejected at the handshake level
- [ ] Revoking a device from the trust store causes subsequent connection attempts from that device to fail

---

## macOS Phase 4 — File Transfer (Send & Receive)

**Goal:** Send and receive files to/from any paired device with integrity checking and resume support.

**Tasks:**
1. Implement a `TransferManager` that speaks the Phase 3 (master plan) chunked protocol over a TLS connection to a paired device: chunk files into 1MB segments, compute per-chunk SHA-256, send a manifest first, then stream chunks.
2. Implement receive-side logic: accept incoming transfer requests (with user confirmation), write chunks to a temp directory, verify per-chunk hashes, assemble the final file, verify the overall hash.
3. Implement resume: on reconnect after interruption, the receiver reports its last confirmed chunk offset; the sender skips already-confirmed chunks.
4. Build the transfer UI: drag-and-drop onto the app window or device list entry to initiate a send; incoming transfer notification with accept/reject; progress bar with speed and ETA; transfer history list.
5. Integrate with macOS share extensions: register the app as a share target so users can send files from Finder's Share menu.

**Deliverables:**
- `/macos/Transfer/TransferManager.swift`
- `/macos/Transfer/ChunkWriter.swift`
- `/macos/Transfer/ResumeState.swift`
- `/macos/Views/TransferProgressView.swift`
- `/macos/Views/TransferHistoryView.swift`
- `/macos/ShareExtension/` (Finder share target)

**Test Gate:**
- [ ] Transfer a 1GB file to another platform, verify SHA-256 matches on both ends
- [ ] Kill the connection mid-transfer, reconnect, confirm resume picks up from the last confirmed chunk (no re-transfer of completed chunks)
- [ ] Drag-and-drop from Finder onto the app window initiates a transfer to the selected device
- [ ] Incoming transfer shows a notification/prompt; rejecting it cancels cleanly on both sides
- [ ] Sustained throughput measured and logged (target: saturate local WiFi link)

---

## macOS Phase 5 — Screen Capture (ScreenCaptureKit)

**Goal:** Capture the Mac's screen (or a single window) as a live frame stream, ready for encoding.

**Tasks:**
1. Implement capture using `SCStreamConfiguration` and `SCStream`, supporting both full-display and single-window capture modes.
2. Request and handle the Screen Recording permission (macOS will prompt the user; handle the denied case gracefully with a clear "open System Settings" nudge).
3. Configure capture for low-latency casting: 30fps default (60fps option), native resolution scaled to a sensible encode resolution (e.g., 1920×1080), `CMSampleBuffer` output in a pixel format suitable for `VideoToolbox` input (NV12/420f).
4. Build a local preview window: a floating panel showing what's being captured in real time, before any encoding or network transport — this is both a development tool and a user-facing "confirm what you're sharing" feature.
5. Handle display changes: external monitor connect/disconnect, resolution changes, display sleep/wake.

**Deliverables:**
- `/macos/Capture/ScreenCapture.swift`
- `/macos/Capture/WindowCapture.swift`
- `/macos/Views/CapturePreviewWindow.swift`

**Test Gate:**
- [ ] Full-display capture runs at a stable 30fps with measured frame timing jitter reported
- [ ] Single-window capture correctly tracks a window as it moves/resizes
- [ ] Permission denial is handled without crash — app shows a clear message directing the user to System Settings > Privacy > Screen Recording
- [ ] Preview window displays the captured feed in real time with no visible delay
- [ ] Memory usage stays flat over a 30-minute capture session (no frame buffer leaks)

---

## macOS Phase 6 — Hardware Encoding (VideoToolbox)

**Goal:** Encode captured frames into H.264 with hardware acceleration, tuned for low-latency streaming.

**Tasks:**
1. Create a `VTCompressionSession` configured for hardware H.264 encoding: Baseline or Main profile, low-latency mode enabled, realtime priority, no B-frames, GOP size of 1–2 seconds.
2. Feed `CMSampleBuffer` frames from Phase 5's capture pipeline directly into the encoder, handling the asynchronous callback-based output.
3. Implement adaptive bitrate: start at a reasonable default (e.g., 4 Mbps for 1080p30), expose an API for the WebRTC layer (Phase 8) to request bitrate changes based on network conditions.
4. Output encoded NAL units wrapped in a format consumable by WebRTC's video track API.
5. Add a stats overlay (debug mode): frame rate in, frame rate out, encode latency per frame, current bitrate, hardware encoder name.

**Deliverables:**
- `/shared/RelayShared/Sources/Encoder/H264Encoder.swift` (shared with iOS)
- `/macos/Capture/EncodePipeline.swift` (macOS-specific capture-to-encoder wiring)

**Test Gate:**
- [ ] Hardware encoding confirmed via `VTSessionCopyProperty` querying the encoder type — not just assumed
- [ ] Encode latency per frame measured and reported (target: <10ms per frame for 1080p)
- [ ] Bitrate changes take effect within 1–2 seconds of being requested
- [ ] Encoder runs stably for 30 minutes without frame drops or memory growth
- [ ] Output NAL units are parseable by a standard H.264 decoder (verify with FFmpeg or similar)

---

## macOS Phase 7 — WebRTC Integration (Cast Pipeline)

**Goal:** Wire the capture+encode pipeline into a WebRTC peer connection so the Mac can cast to any other Relay device.

**Tasks:**
1. Integrate `libwebrtc` (Google's WebRTC library) via a prebuilt macOS framework or build from source.
2. Implement the signaling client: connect to the local signaling server (from master Phase 1), exchange SDP offer/answer and ICE candidates with the target device.
3. Create a `RTCPeerConnection`, add the encoded video as a custom video track (using WebRTC's external video source API to feed encoded frames rather than letting WebRTC re-capture/re-encode).
4. Implement the receiving side: accept an incoming peer connection, decode the received video track, render it in a SwiftUI view using `MTKView` or `AVSampleBufferDisplayLayer`.
5. Add a WebRTC data channel for the subtitle cue transport (Phase 9 will use this).

**Deliverables:**
- `/macos/Cast/WebRTCClient.swift`
- `/macos/Cast/SignalingClient.swift`
- `/macos/Cast/CastSender.swift`
- `/macos/Cast/CastReceiver.swift`
- `/macos/Views/CastReceiverView.swift`

**Test Gate:**
- [ ] macOS successfully establishes a WebRTC peer connection with at least one other platform via the signaling server
- [ ] Cast from macOS to another device shows live video with measured glass-to-glass latency
- [ ] Cast from another device to macOS renders correctly in the receiver view
- [ ] Adaptive bitrate engages when network conditions change (verified by logging bitrate changes during a deliberate WiFi degradation test)
- [ ] Data channel opens successfully alongside the video track

---

## macOS Phase 8 — Subtitle Rendering & Speech-to-Text

**Goal:** Generate live captions from audio on the casting Mac and display incoming captions when receiving a cast.

**Tasks:**
1. Integrate Apple's `Speech` framework for on-device speech-to-text: capture system audio (or microphone) alongside the screen capture, feed it to `SFSpeechRecognizer` for live transcription.
2. Convert transcription results into timed WebVTT-style cues and send them over the WebRTC data channel (from Phase 7) to the receiving device.
3. Build the caption renderer: an overlay view on the cast receiver that displays incoming cues with correct timing, styled as semi-transparent subtitles at the bottom of the video.
4. Implement SRT/VTT file loading: when casting a local video file, allow the user to attach a subtitle file that gets sent as pre-timed cues instead of live transcription.
5. Add subtitle settings: font size, position, background opacity, language selection for the speech recognizer.

**Deliverables:**
- `/macos/Subtitles/SpeechTranscriber.swift`
- `/macos/Subtitles/CueTransport.swift` (send/receive over data channel)
- `/macos/Subtitles/SubtitleFileLoader.swift`
- `/macos/Views/CaptionOverlayView.swift`
- `/macos/Views/SubtitleSettingsView.swift`

**Test Gate:**
- [ ] Live captions appear on the receiving device within a measured latency of the spoken audio
- [ ] Caption sync drift stays under 500ms over a 10-minute session
- [ ] Loading an SRT file and casting a video shows correctly timed subtitles on the receiver
- [ ] Caption overlay is legible over both light and dark video content
- [ ] Subtitle settings (size, position) persist across app restarts

---

## macOS Phase 9 — UI Polish & System Integration

**Goal:** Make the macOS app feel like a real, native macOS citizen — not a developer prototype.

**Tasks:**
1. Implement a menu bar extra (system tray icon) for quick access: show connected devices, start/stop casting, recent transfers — without needing the full app window open.
2. Add macOS notifications: incoming transfer requests, cast invitations, transfer completion.
3. Implement keyboard shortcuts: global hotkey to start/stop casting, shortcut to open the device list.
4. Dark mode / light mode support: ensure all custom views respect the system appearance setting.
5. Add a proper Settings window (SwiftUI `Settings` scene): general preferences, network settings, trusted devices management, subtitle preferences, about/version info.
6. Implement drag-and-drop everywhere it makes sense: drop files onto a device in the list to transfer, drop an SRT file onto the cast window to load subtitles.
7. Handle app lifecycle correctly: backgrounding, sleep/wake reconnection, login-item support (launch at login).

**Deliverables:**
- `/macos/Views/MenuBarExtra.swift`
- `/macos/Views/SettingsView.swift`
- `/macos/App/AppDelegate+Notifications.swift`
- `/macos/App/AppDelegate+Shortcuts.swift`

**Test Gate:**
- [ ] Menu bar extra shows live device count and allows starting a cast without opening the main window
- [ ] Incoming transfer triggers a macOS notification; clicking the notification opens the transfer UI
- [ ] App correctly reconnects to paired devices after macOS sleep/wake without user intervention
- [ ] All views render correctly in both light and dark mode
- [ ] The app can be set as a login item and launches correctly at login

---

## macOS Phase 10 — Hardening, Notarization & Release

**Goal:** Ship a signed, notarized macOS app that a real user can download and run without Gatekeeper complaints.

**Tasks:**
1. Code-sign with a Developer ID certificate (required for notarization and for Screen Recording permission to work reliably).
2. Submit for Apple notarization via `notarytool`; resolve any issues flagged by the notarization scan.
3. Package as a DMG with a standard macOS drag-to-Applications installer.
4. Run a full security audit: verify TLS is enforced on all connections, no plaintext fallbacks, certificate pinning works, the trust store can't be bypassed.
5. Performance profiling: CPU, memory, GPU, and energy impact during a sustained cast session — optimize any hot spots.
6. Write the macOS-specific section of the README: system requirements, permissions needed, known limitations.
7. Clean install test: install the DMG on a Mac that has never run the app, complete the full flow (discovery → pairing → transfer → cast → subtitles) start to finish.

**Deliverables:**
- Signed, notarized `.app` inside a `.dmg`
- `/macos/RELEASE_NOTES.md`
- Security audit checklist committed to the repo

**Test Gate:**
- [ ] Notarization succeeds; the DMG passes `spctl --assess` on a fresh Mac
- [ ] Clean install on a new Mac completes the full flow without any undocumented manual steps
- [ ] 1-hour soak test: continuous casting with no memory leaks, no frame drops, no crashes
- [ ] CPU usage during idle (discovered but not casting) is near zero
- [ ] All security audit checklist items pass

---
---

# iOS App — 10-Phase Roadmap

**Stack:** Swift, SwiftUI, ReplayKit, VideoToolbox, Network.framework, libwebrtc
**Directory:** `/ios`

---

## iOS Phase 1 — Project Scaffold & Shared Package Integration

**Goal:** A buildable Xcode project targeting iOS 16+ with the shared Swift package wired in.

**Tasks:**
1. Create the Xcode project with a SwiftUI app lifecycle, targeting iOS 16+ (for modern SwiftUI and ReplayKit stability).
2. Configure entitlements: App Groups (shared between the main app and the Broadcast Upload Extension), Network (multicast for Bonjour), Background Modes (audio, processing — needed for continued capture when the app is backgrounded).
3. Add the Broadcast Upload Extension target (this is a separate binary that iOS loads for system-wide screen capture).
4. Integrate the `RelayShared` SPM package from macOS Phase 1 — the encoder, protocol types, and crypto utilities should compile for iOS without changes.
5. Integrate `/protocol` Protobuf types via `swift-protobuf`.

**Deliverables:**
- `/ios/Relay.xcodeproj`
- `/ios/RelayApp/` — SwiftUI entry point
- `/ios/BroadcastExtension/` — Broadcast Upload Extension target (skeleton)
- Shared `RelayShared` package compiling for both iOS and macOS

**Test Gate:**
- [ ] `xcodebuild build -sdk iphoneos` succeeds for both the app target and the extension target
- [ ] `RelayShared` package links correctly in the iOS target with no source duplication from macOS
- [ ] App launches on a real device (not just simulator) and shows a placeholder UI
- [ ] Broadcast Upload Extension appears in the iOS screen recording picker (Control Center)

---

## iOS Phase 2 — Bonjour Discovery & Device List UI

**Goal:** The iPhone/iPad advertises itself and discovers other Relay devices on the local network.

**Tasks:**
1. Implement Bonjour advertisement and browsing using `NWBrowser` and `NWListener` (same API family as macOS — much of the code should be shareable via `RelayShared`).
2. Handle iOS-specific network permission: the Local Network permission prompt (iOS shows this on first multicast/Bonjour use; handle the denied case with a Settings redirect).
3. Build the device list UI in SwiftUI: a list of discovered devices with platform icons, connection status, and pull-to-refresh.
4. Handle WiFi ↔ cellular transitions: detect when the device leaves WiFi (and discovery becomes impossible), show an appropriate message.

**Deliverables:**
- `/shared/RelayShared/Sources/Discovery/BonjourService.swift` (shared implementation)
- `/ios/Views/DeviceListView.swift`
- `/ios/Network/NetworkMonitor.swift` (WiFi/cellular state tracking)

**Test Gate:**
- [ ] iOS device appears in other platforms' device lists within 5 seconds
- [ ] Denying the Local Network permission shows a clear message with a button to open Settings
- [ ] Switching from WiFi to cellular clears the device list and shows an offline message
- [ ] Discovery works identically whether the app is in the foreground or recently backgrounded

---

## iOS Phase 3 — TLS Pairing & Trust Store

**Goal:** Secure pairing with any other Relay device, with certificates stored in the iOS Keychain.

**Tasks:**
1. Reuse the `KeyManager` and `PairingHandshake` from `RelayShared` (written in macOS Phase 3), adapting only the Keychain access group to use the iOS App Group.
2. Build the iOS pairing UI: a sheet presenting the 6-digit confirmation code with large, easily readable digits (important on a phone screen), plus Accept/Reject buttons.
3. Implement the trust store using iOS Keychain with App Group sharing (so the Broadcast Upload Extension can also access paired device certificates).
4. Add a trusted devices management screen in Settings.

**Deliverables:**
- `/ios/Views/PairingSheet.swift`
- `/ios/Views/TrustedDevicesView.swift`
- Shared `RelayShared` Keychain code adapted for iOS App Group

**Test Gate:**
- [ ] Pairing between iOS and at least two other platforms completes successfully
- [ ] Certificates persist across app restarts and are accessible from the Broadcast Upload Extension
- [ ] Revoking a device causes immediate connection rejection
- [ ] Pairing UI is usable and legible on the smallest supported iPhone screen

---

## iOS Phase 4 — File Transfer (Send & Receive)

**Goal:** Send and receive files on iOS with system integration via the Share Sheet.

**Tasks:**
1. Reuse the `TransferManager` from `RelayShared`, adapting storage paths to the iOS sandbox (Documents directory, with File Provider support for Files app visibility).
2. Build the transfer UI: incoming transfer prompt (iOS alert style), progress view, transfer history.
3. Implement a Share Extension so users can send files/photos/URLs to a Relay device from any app's share sheet.
4. Implement receive-side file handling: save received files to the app's Documents directory, make them visible in the iOS Files app, and offer to open them with the appropriate app.
5. Handle background transfers: if the app is backgrounded mid-transfer, use a background task (`BGProcessingTask`) to keep it alive long enough to complete.

**Deliverables:**
- `/ios/Transfer/iOSTransferAdapter.swift` (iOS-specific wrappers around shared TransferManager)
- `/ios/Views/TransferProgressView.swift`
- `/ios/Views/TransferHistoryView.swift`
- `/ios/ShareExtension/` — iOS Share Extension target

**Test Gate:**
- [ ] Transfer a 500MB+ file to/from iOS, verify SHA-256 match
- [ ] Resume works after deliberately killing the app mid-transfer and reopening it
- [ ] Share Extension appears in the iOS share sheet and successfully sends a file/photo to a paired device
- [ ] Received files appear in the Files app under the Relay folder
- [ ] Background transfer completes even if the user switches to another app

---

## iOS Phase 5 — Screen Capture (ReplayKit)

**Goal:** Capture the full iOS screen (system-wide) using the Broadcast Upload Extension, and in-app content using `RPScreenRecorder`.

**Tasks:**
1. Implement the Broadcast Upload Extension (`RPBroadcastSampleHandler`): receive `CMSampleBuffer` frames from the system, forward them to the main app via App Group shared memory or an IPC mechanism (e.g., `CFMessagePort`, socket, or Darwin notifications + shared `mmap`).
2. Implement in-app capture using `RPScreenRecorder.shared().startCapture` as a simpler fallback (captures only the app's own content, no system UI).
3. Handle the iOS capture lifecycle: the user initiates system-wide capture from Control Center (not from within the app — this is an iOS requirement), so the app needs to guide the user through this flow with clear instructions.
4. Build a capture status indicator in the app UI showing whether capture is active, which mode (system-wide vs. in-app), and a stop button.

**Deliverables:**
- `/ios/BroadcastExtension/SampleHandler.swift`
- `/ios/Capture/BroadcastReceiver.swift` (receives frames from the extension in the main app)
- `/ios/Capture/InAppCapture.swift`
- `/ios/Views/CaptureStatusView.swift`
- `/ios/Views/CaptureInstructionsView.swift`

**Test Gate:**
- [ ] System-wide capture via Broadcast Extension captures the iOS home screen and third-party (non-DRM) apps
- [ ] In-app capture works as a fallback when the user doesn't want to use the system-wide flow
- [ ] Frame delivery from the extension to the main app is reliable with no dropped frames under normal load
- [ ] Capture runs stably for 30 minutes on a real device with battery and thermal impact logged
- [ ] Denying the screen recording permission is handled gracefully

---

## iOS Phase 6 — Hardware Encoding (VideoToolbox, Shared)

**Goal:** Encode captured frames using the same `H264Encoder` from the shared package, tuned for iOS's thermal and battery constraints.

**Tasks:**
1. Wire the shared `H264Encoder` (from `RelayShared`, written in macOS Phase 6) to the iOS capture pipeline — this should work with zero iOS-specific encoder code if the shared package was designed correctly.
2. Tune encoding parameters for iOS: lower default bitrate (e.g., 2 Mbps for 720p) to reduce battery drain, shorter keyframe interval for faster recovery from packet loss on mobile WiFi.
3. Handle thermal throttling: monitor `ProcessInfo.thermalState` and reduce capture resolution/framerate if the device overheats during a long cast session.
4. Ensure the Broadcast Upload Extension can encode independently (it runs in a separate process with tight memory limits — test that the encoder works within the extension's ~50MB memory ceiling).

**Deliverables:**
- `/ios/Capture/iOSEncodePipeline.swift` (iOS-specific wiring, thermal adaptation)
- Verification that `RelayShared/H264Encoder` works unmodified on iOS

**Test Gate:**
- [ ] Hardware encoding confirmed on iOS (same `VTSessionCopyProperty` check as macOS)
- [ ] Encoding within the Broadcast Extension stays under the 50MB memory limit
- [ ] Thermal throttling reduces quality gracefully instead of crashing or stuttering
- [ ] Battery drain during a 30-minute encode session is measured and documented
- [ ] Encoded output is decodable by the macOS and Android receivers (cross-platform compatibility)

---

## iOS Phase 7 — WebRTC Integration (Cast Pipeline)

**Goal:** The iPhone can cast to and receive casts from any other Relay device via WebRTC.

**Tasks:**
1. Integrate `libwebrtc` for iOS (Google provides prebuilt iOS frameworks, or build from source alongside macOS).
2. Reuse `SignalingClient` from `RelayShared` (written in macOS Phase 7) to connect to the local signaling server.
3. Wire the iOS encode pipeline output into a WebRTC video track.
4. Implement the receiver: decode incoming WebRTC video and render in a `UIView`/SwiftUI view using `RTCMTLVideoView` (Metal-backed, hardware-decoded).
5. Handle iOS-specific lifecycle: casting should pause gracefully when the app is backgrounded or a phone call comes in, and resume when the app returns.

**Deliverables:**
- `/ios/Cast/iOSWebRTCClient.swift`
- `/ios/Cast/CastSender.swift`
- `/ios/Cast/CastReceiver.swift`
- `/ios/Views/CastReceiverView.swift`

**Test Gate:**
- [ ] iOS successfully casts to at least two other platforms with measured glass-to-glass latency
- [ ] iOS receives a cast from at least two other platforms and renders it correctly
- [ ] Incoming phone call pauses the cast; returning to the app resumes it without re-establishing the connection
- [ ] Adaptive bitrate engages on iOS (verified by logging during WiFi signal degradation)
- [ ] Picture-in-Picture works for the received cast view (if implemented as an `AVPictureInPictureController`)

---

## iOS Phase 8 — Subtitle Rendering & Speech-to-Text

**Goal:** Live captions generated on the iPhone and subtitle display when receiving a cast.

**Tasks:**
1. Integrate Apple's `Speech` framework for on-device transcription (same API as macOS — shareable logic via `RelayShared`).
2. Handle the iOS Speech Recognition permission and the microphone permission (both are required; handle denials with clear Settings redirects).
3. Send timed cues over the WebRTC data channel using the shared `CueTransport`.
4. Build the caption overlay for the receiver view: semi-transparent subtitle bar at the bottom of the cast view, respecting Dynamic Type for accessibility.
5. Support SRT/VTT file import via the iOS Files picker.

**Deliverables:**
- `/ios/Subtitles/iOSSpeechTranscriber.swift`
- `/ios/Views/CaptionOverlayView.swift`
- `/ios/Subtitles/SubtitleFilePicker.swift`

**Test Gate:**
- [ ] Live captions appear on a receiving device with measured latency
- [ ] Subtitle sync drift under 500ms over 10 minutes
- [ ] Caption overlay respects Dynamic Type (large accessibility text sizes)
- [ ] SRT/VTT file import works via Files picker
- [ ] Denying speech/microphone permissions disables live captions but still allows file-based subtitles

---

## iOS Phase 9 — UI Polish & iOS System Integration

**Goal:** A polished iOS app that feels at home on the platform.

**Tasks:**
1. Implement iPad support: adaptive layout using `NavigationSplitView`, full use of the wider screen for side-by-side device list + cast view.
2. Add Shortcuts/Siri integration: "Cast to [device name]", "Send [file] to [device]" as Siri Shortcuts.
3. Implement haptic feedback on key interactions (pairing confirmation, transfer complete).
4. Add widgets: a Home Screen widget showing currently connected/paired devices.
5. Implement proper multitasking: Slide Over and Split View on iPad, correct restoration of state after app backgrounding.
6. Add accessibility: VoiceOver labels on all interactive elements, sufficient contrast ratios on all text.

**Deliverables:**
- `/ios/Views/iPadLayout.swift`
- `/ios/Shortcuts/RelayShortcuts.swift`
- `/ios/Widgets/`
- VoiceOver audit document

**Test Gate:**
- [ ] iPad layout uses the full screen effectively in landscape (no phone-style stretched layout)
- [ ] At least two Siri Shortcuts work end-to-end ("Cast to Mac", "Send file to Android")
- [ ] VoiceOver can navigate the entire app and complete a transfer without sighted assistance
- [ ] Home Screen widget shows live device status
- [ ] App restores state correctly after being killed and relaunched by iOS

---

## iOS Phase 10 — Hardening, Provisioning & Release

**Goal:** A testable iOS build ready for TestFlight or direct device installation.

**Tasks:**
1. Configure proper App Store provisioning profiles for the main app, Broadcast Upload Extension, and Share Extension.
2. Run the full security audit (shared checklist with macOS Phase 10).
3. Performance and battery profiling: document CPU, memory, thermal, and battery impact for each major operation (discovery idle, active transfer, active cast).
4. Test on multiple device types: smallest current iPhone, largest current iPhone, iPad.
5. Clean install test on a device that has never run the app: complete the full discovery → pair → transfer → cast → subtitles flow.
6. Prepare for TestFlight submission (or Ad Hoc distribution for non-App-Store use): resolve any App Review-relevant issues (privacy manifest, required reason APIs, etc.).

**Deliverables:**
- Signed `.ipa` (Ad Hoc or TestFlight)
- `/ios/RELEASE_NOTES.md`
- Battery/performance profiling report

**Test Gate:**
- [ ] Clean install on a new device completes the full flow without undocumented manual steps
- [ ] Battery drain during a 30-minute cast is documented and acceptable (target: <15% on a modern iPhone)
- [ ] App runs without crashes across 3+ different device types
- [ ] All security audit checklist items pass
- [ ] App binary size is reasonable (<50MB before App Thinning)

---
---

# Android App — 10-Phase Roadmap

**Stack:** Kotlin, Jetpack Compose, MediaProjection, MediaCodec, Android NSD, libwebrtc
**Directory:** `/android`

---

## Android Phase 1 — Project Scaffold & Build Pipeline

**Goal:** A clean, buildable Android project with Protobuf integration and CI-ready Gradle configuration.

**Tasks:**
1. Create the Android project using Kotlin + Jetpack Compose, targeting API 29+ (Android 10 — minimum for stable `MediaProjection` behavior post-background-restrictions).
2. Configure Gradle with Protobuf plugin to generate Kotlin types from the shared `/common/protocol/*.proto` files.
3. Set up the project structure: feature modules for discovery, transfer, capture, cast, and subtitles.
4. Add dependency injection (Hilt/Dagger or Koin) and coroutine-based architecture for async operations.
5. Add a command-line build script (`./gradlew assembleDebug`) for CI and Claude Code verification.

**Deliverables:**
- `/android/app/` — Compose entry point
- `/android/build.gradle.kts` (root) and module-level build files
- `/android/proto/` — symlink or copy of shared Protobuf definitions
- Gradle build producing a debug `.apk`

**Test Gate:**
- [ ] `./gradlew assembleDebug` succeeds with zero errors
- [ ] Generated Protobuf Kotlin types compile and are accessible from all feature modules
- [ ] App launches on a real Android device and shows a placeholder Compose UI
- [ ] ProGuard/R8 rules don't strip Protobuf-generated classes (verify with a release build)

---

## Android Phase 2 — NSD Discovery & Device List UI

**Goal:** The Android app advertises and discovers Relay devices on the local network using Android's NSD (which is mDNS-compatible).

**Tasks:**
1. Implement service registration using `NsdManager.registerService()` with service type `_relay._tcp`, including device metadata in TXT records.
2. Implement service discovery using `NsdManager.discoverServices()`, maintaining a live `StateFlow` of discovered peers.
3. Handle Android-specific quirks: NSD can be flaky on some manufacturers — implement retry logic and a manual refresh fallback.
4. Build the device list UI in Jetpack Compose: a `LazyColumn` showing discovered devices with platform icons, names, and status indicators.
5. Handle the nearby devices permission (`NEARBY_WIFI_DEVICES` on Android 13+).

**Deliverables:**
- `/android/discovery/NsdDiscovery.kt`
- `/android/discovery/DeviceListViewModel.kt`
- `/android/ui/screens/DeviceListScreen.kt`

**Test Gate:**
- [ ] Android device appears in Apple devices' Bonjour browse results (confirming NSD/mDNS interoperability)
- [ ] Apple and web devices appear in the Android device list within 5 seconds
- [ ] NSD failure/restart is handled gracefully (no silent failure leaving the device invisible)
- [ ] Device list updates in real time as devices come and go on the network
- [ ] Nearby devices permission is requested at runtime on Android 13+, with a rationale dialog

---

## Android Phase 3 — TLS Pairing & Trust Store

**Goal:** Secure pairing with certificate persistence in Android Keystore.

**Tasks:**
1. Implement key generation and storage using the Android Keystore system (hardware-backed on most modern devices).
2. Implement the pairing handshake speaking the same protocol as the Apple/web implementations: key exchange → 6-digit code derivation → user confirmation → certificate storage.
3. Build the pairing UI in Compose: a dialog showing the confirmation code with large digits and Accept/Reject buttons.
4. Implement the trust store backed by Android Keystore, with a settings screen for managing trusted devices.
5. Use the stored certificates for all TLS connections (via a custom `TrustManager` and `KeyManager` in Java's SSL stack).

**Deliverables:**
- `/android/security/KeyManager.kt`
- `/android/security/PairingHandshake.kt`
- `/android/security/TrustStore.kt`
- `/android/ui/screens/PairingScreen.kt`
- `/android/ui/screens/TrustedDevicesScreen.kt`

**Test Gate:**
- [ ] Pairing between Android and at least two other platforms completes successfully with matching codes
- [ ] Certificates are stored in hardware-backed Keystore (verified via `KeyInfo.isInsideSecureHardware()` on supported devices)
- [ ] Unpaired device connections are rejected at the TLS level
- [ ] Trust store survives app updates and device restarts
- [ ] Revoking a device takes immediate effect

---

## Android Phase 4 — File Transfer (Send & Receive)

**Goal:** Full file transfer with Android system integration: share intent, notification progress, SAF integration.

**Tasks:**
1. Implement the chunked transfer protocol in Kotlin (matching the spec from master Phase 3), with coroutine-based async I/O.
2. Build the transfer UI: incoming transfer notification (using `NotificationCompat` with progress), in-app progress view, transfer history.
3. Implement Android share intent integration: register the app as a share target so users can send files/images from any app via the Android share sheet.
4. Use `Storage Access Framework` (SAF) or `MediaStore` for saving received files in a user-accessible location (Downloads folder).
5. Implement a foreground service for ongoing transfers so they survive the app being backgrounded.

**Deliverables:**
- `/android/transfer/TransferManager.kt`
- `/android/transfer/TransferService.kt` (foreground service)
- `/android/ui/screens/TransferScreen.kt`
- `/android/transfer/ShareReceiver.kt` (intent filter for share)
- `AndroidManifest.xml` updates for share intent and foreground service

**Test Gate:**
- [ ] Transfer a 500MB+ file to/from Android, verify SHA-256 match
- [ ] Resume works after killing the app mid-transfer
- [ ] Sharing a photo from the Android gallery to a Relay device works via the share sheet
- [ ] Received files appear in the Downloads folder and are accessible from the Files app
- [ ] Transfer continues in the foreground service when the app is backgrounded

---

## Android Phase 5 — Screen Capture (MediaProjection)

**Goal:** Capture the Android screen using the legitimate MediaProjection consent flow.

**Tasks:**
1. Implement `MediaProjection` capture: launch the system consent dialog via `MediaProjectionManager.createScreenCaptureIntent()`, handle the result, create a `VirtualDisplay` that renders to a `Surface` connected to `MediaCodec` (Phase 6).
2. Run the capture in a foreground service with a persistent notification (required by Android 10+ for `MediaProjection` to survive backgrounding).
3. Handle the consent lifecycle: the user must re-grant permission after each device reboot (Android policy), the app must detect this and re-prompt gracefully.
4. Build a capture status notification and in-app indicator showing that capture is active.
5. Handle edge cases: screen rotation, multi-window mode, device sleep/wake.

**Deliverables:**
- `/android/capture/MediaProjectionCapture.kt`
- `/android/capture/CaptureService.kt` (foreground service)
- `/android/ui/components/CaptureStatusIndicator.kt`

**Test Gate:**
- [ ] User consent dialog appears correctly and capture starts on approval
- [ ] Denying consent is handled gracefully (no crash, clear retry option)
- [ ] Capture continues when the user switches to another app (foreground service)
- [ ] Screen rotation mid-capture is handled (VirtualDisplay reconfigured)
- [ ] 30-minute soak test: stable capture with battery and thermal impact logged

---

## Android Phase 6 — Hardware Encoding (MediaCodec)

**Goal:** Encode captured frames via hardware H.264 using MediaCodec, tuned for low-latency streaming.

**Tasks:**
1. Configure `MediaCodec` for H.264 encoding in surface input mode (the `VirtualDisplay` renders directly to the codec's input surface — zero-copy path, this is critical for performance).
2. Tune for low latency: Baseline profile, `KEY_LATENCY` flag if supported, no B-frames, 1–2 second keyframe interval, constant bitrate mode.
3. Implement adaptive bitrate: expose an API for the WebRTC layer to request bitrate changes; apply them via `MediaCodec.setParameters()` (dynamic bitrate change without restarting the codec).
4. Output encoded NAL units in a format consumable by WebRTC.
5. Handle device-specific MediaCodec quirks: some vendors have buggy codec implementations — add known-device workarounds where necessary.

**Deliverables:**
- `/android/capture/HardwareEncoder.kt`
- `/android/capture/EncoderConfig.kt` (tuning profiles per device tier)

**Test Gate:**
- [ ] Hardware encoding confirmed (verify codec name is not `OMX.google.h264.encoder`, which is the software fallback)
- [ ] Encode latency per frame measured (<15ms target for 1080p)
- [ ] Dynamic bitrate changes take effect without codec restart (verified by logging)
- [ ] Encoder is stable for 30 minutes with no frame drops on at least 3 different Android devices
- [ ] Output is decodable by Apple and web receivers

---

## Android Phase 7 — WebRTC Integration (Cast Pipeline)

**Goal:** The Android device can cast to and receive casts from any other Relay device.

**Tasks:**
1. Integrate `libwebrtc` for Android (Google provides prebuilt AARs, or build from source).
2. Implement the signaling client using Kotlin coroutines and WebSocket to connect to the local signaling server.
3. Feed the `MediaCodec` encoded output into a WebRTC video track using a custom `VideoCapturer`/`VideoSource`.
4. Implement the receiver: decode incoming WebRTC video and render it in a `SurfaceViewRenderer` within a Compose UI.
5. Handle Android-specific lifecycle: pause/resume cast on activity lifecycle changes, handle doze mode and battery optimization.

**Deliverables:**
- `/android/cast/WebRTCClient.kt`
- `/android/cast/SignalingClient.kt`
- `/android/cast/CastSender.kt`
- `/android/cast/CastReceiver.kt`
- `/android/ui/screens/CastReceiverScreen.kt`

**Test Gate:**
- [ ] Android casts to at least two other platforms with measured glass-to-glass latency
- [ ] Android receives a cast from at least two other platforms
- [ ] Cast survives an activity lifecycle pause/resume (e.g., switching apps and coming back)
- [ ] Adaptive bitrate engages during network degradation
- [ ] Data channel opens alongside the video track for subtitle transport

---

## Android Phase 8 — Subtitle Rendering & Speech-to-Text

**Goal:** Live captions from the Android device and subtitle display when receiving.

**Tasks:**
1. Integrate Android's `SpeechRecognizer` for on-device speech-to-text (or Whisper.cpp via JNI for consistency with other platforms).
2. Handle the `RECORD_AUDIO` permission with a runtime request and rationale dialog.
3. Send timed cues over the WebRTC data channel.
4. Build the caption overlay for the receiver: a Compose overlay rendered on top of the cast `SurfaceView` with semi-transparent background and configurable text size.
5. Implement SRT/VTT file loading via Android's file picker (`Intent.ACTION_OPEN_DOCUMENT`).

**Deliverables:**
- `/android/subtitles/SpeechTranscriber.kt`
- `/android/subtitles/CueTransport.kt`
- `/android/subtitles/SubtitleFileLoader.kt`
- `/android/ui/components/CaptionOverlay.kt`

**Test Gate:**
- [ ] Live captions appear on a receiving device with measured latency
- [ ] Subtitle sync drift under 500ms over 10 minutes
- [ ] Caption overlay is legible over video content, with adjustable text size
- [ ] SRT/VTT file import works via the file picker
- [ ] Offline speech recognition works on supported devices (no internet dependency)

---

## Android Phase 9 — UI Polish & Android System Integration

**Goal:** A polished Android app that uses platform features properly.

**Tasks:**
1. Implement Material 3 (Material You) theming with dynamic color on Android 12+.
2. Add Quick Settings tile for starting/stopping a cast directly from the notification shade.
3. Implement Android widget showing connected devices.
4. Add proper notification channels: separate channels for transfers, cast invitations, and system status, respecting user channel preferences.
5. Implement tablet/foldable support: adaptive layout using `WindowSizeClass`.
6. Add accessibility: content descriptions on all interactive elements, TalkBack testing.
7. Handle battery optimization: guide users to exempt the app from Doze if needed for reliable background casting.

**Deliverables:**
- `/android/ui/theme/` (Material You dynamic theming)
- `/android/tile/CastTileService.kt`
- `/android/widget/`
- `/android/ui/screens/TabletLayout.kt`

**Test Gate:**
- [ ] Dynamic color adapts to the device wallpaper on Android 12+
- [ ] Quick Settings tile toggles casting and reflects current state
- [ ] App layout adapts correctly on a tablet (no phone-style stretched layout)
- [ ] TalkBack can navigate the entire app and complete a transfer
- [ ] Notifications use proper channels and respect user do-not-disturb settings

---

## Android Phase 10 — Hardening, Signing & Release

**Goal:** A signed release APK/AAB ready for sideload or Play Store submission.

**Tasks:**
1. Configure release signing with a proper keystore (not the debug key).
2. Enable R8/ProGuard with optimized rules — verify Protobuf, WebRTC, and reflection-dependent code is preserved.
3. Run the full security audit (shared checklist).
4. Test on a range of devices: low-end (2GB RAM, old GPU), mid-range, flagship — ensure capture/encode degrades gracefully on weaker hardware.
5. Performance profiling: CPU, memory, GPU, battery, and thermal across device tiers.
6. Clean install test: install the signed APK on a device that has never run the app, complete the full flow.
7. Prepare for Play Store submission (or F-Droid/sideload): target API level compliance, privacy policy, etc.

**Deliverables:**
- Signed release `.apk` and `.aab`
- `/android/RELEASE_NOTES.md`
- Device compatibility matrix (tested devices and results)

**Test Gate:**
- [ ] Clean install on a new device completes the full flow
- [ ] App runs on a low-end device without crashes (capture/encode may run at reduced quality)
- [ ] R8-optimized release build passes all functionality tests
- [ ] APK size is reasonable (<30MB before asset download)
- [ ] All security audit checklist items pass
- [ ] No crashes or ANRs in a 1-hour mixed-use soak test

---
---

# Web App — 10-Phase Roadmap

**Stack:** React, TypeScript, WebRTC (browser-native), WebSocket, Web Crypto API
**Directory:** `/web`

---

## Web Phase 1 — Project Scaffold & Build Pipeline

**Goal:** A clean React + TypeScript project with Protobuf types and a dev server.

**Tasks:**
1. Initialize the project with Vite + React + TypeScript (fast dev server, modern build pipeline).
2. Integrate Protobuf types from `/protocol` using `protobuf-ts` or `ts-proto` to generate TypeScript types.
3. Set up the project structure: feature directories for discovery, transfer, cast, and subtitles.
4. Configure ESLint + Prettier for code quality.
5. Add a local HTTPS dev server (self-signed cert) — needed because several browser APIs (WebRTC, `getDisplayMedia`, Web Crypto) require a secure context.

**Deliverables:**
- `/web/package.json`, `/web/vite.config.ts`
- `/web/src/proto/` — generated TypeScript types
- `/web/src/App.tsx` — placeholder UI
- HTTPS dev server configuration

**Test Gate:**
- [ ] `npm run build` produces a working production bundle with zero errors
- [ ] Generated Protobuf types compile and are importable from application code
- [ ] Dev server runs on HTTPS and the app loads in Chrome/Firefox/Safari
- [ ] TypeScript strict mode is enabled with no type errors

---

## Web Phase 2 — Signaling-Based Discovery & Device List UI

**Goal:** The web app discovers and is discovered by other Relay devices via the signaling server's device registry.

**Tasks:**
1. Implement a WebSocket client that connects to the local signaling server's device registry endpoint.
2. Register the web app as a device on connection (sending browser name, platform info, capabilities).
3. Subscribe to the live device registry: receive real-time add/remove events as native devices come and go.
4. Build the device list UI in React: a responsive list/grid of discovered devices with platform icons, names, and connection status.
5. Handle connection loss to the signaling server: show offline state, auto-reconnect with exponential backoff.

**Deliverables:**
- `/web/src/discovery/signaling-registry.ts`
- `/web/src/discovery/useDevices.ts` (React hook)
- `/web/src/components/DeviceList.tsx`

**Test Gate:**
- [ ] Web app appears in native apps' device lists within 5 seconds of opening the page
- [ ] Native devices appear in the web app's device list in real time
- [ ] Closing the browser tab removes the web app from native device lists
- [ ] Signaling server disconnect triggers a visible offline indicator; reconnect restores the device list
- [ ] Works in Chrome, Firefox, and Safari

---

## Web Phase 3 — Web Crypto Pairing & Trust Store

**Goal:** Pairing and certificate management using the Web Crypto API, with persistence in IndexedDB.

**Tasks:**
1. Generate an ECDSA P-256 keypair using `SubtleCrypto.generateKey()`, stored in IndexedDB.
2. Implement the pairing handshake over the signaling server's WebSocket: key exchange → code derivation → user confirmation → certificate storage.
3. Build the pairing UI: a modal showing the 6-digit confirmation code with clear Accept/Reject buttons.
4. Implement the trust store using IndexedDB: persist paired device certificates, with a settings panel for viewing and revoking trusted devices.
5. Use the stored keypair/certificates for DTLS in WebRTC peer connections (WebRTC handles DTLS natively — the web app provides its certificate via `RTCPeerConnection` configuration).

**Deliverables:**
- `/web/src/security/key-manager.ts`
- `/web/src/security/pairing-handshake.ts`
- `/web/src/security/trust-store.ts`
- `/web/src/components/PairingModal.tsx`
- `/web/src/components/TrustedDevices.tsx`

**Test Gate:**
- [ ] Pairing between the web app and at least two native platforms completes with matching codes
- [ ] Keys persist in IndexedDB across page reloads and browser restarts
- [ ] Revoking a device prevents future WebRTC connections from that device
- [ ] Pairing works in Chrome, Firefox, and Safari (Web Crypto API compatibility)
- [ ] Private keys are non-extractable (`extractable: false` in `generateKey`)

---

## Web Phase 4 — File Transfer (Send & Receive)

**Goal:** Full file transfer in the browser, speaking the same chunked protocol as the native apps.

**Tasks:**
1. Implement the chunked transfer protocol over a WebRTC data channel (or a direct WebSocket to the signaling server as a relay — data channel is preferred for direct peer-to-peer, but the server relay is the fallback when direct connection fails).
2. Implement sending: use the File System Access API (`showOpenFilePicker`) for file selection, read in chunks, compute per-chunk SHA-256 using `SubtleCrypto.digest()`.
3. Implement receiving: reassemble chunks, verify hashes, trigger a download via `Blob` + `URL.createObjectURL` or save directly using File System Access API (`showSaveFilePicker`).
4. Build the transfer UI: drag-and-drop zone on the page, file picker button, progress bar with speed/ETA, transfer history.
5. Handle large files: use streaming reads (`ReadableStream` from the file) to avoid loading the entire file into memory.

**Deliverables:**
- `/web/src/transfer/transfer-manager.ts`
- `/web/src/transfer/chunk-hasher.ts` (Web Crypto-based)
- `/web/src/components/TransferZone.tsx` (drag-and-drop + file picker)
- `/web/src/components/TransferProgress.tsx`
- `/web/src/components/TransferHistory.tsx`

**Test Gate:**
- [ ] Transfer a 500MB+ file to/from the web app, verify SHA-256 match
- [ ] Resume works after page reload mid-transfer (resume state stored in IndexedDB)
- [ ] Drag-and-drop a file onto the page initiates a transfer to the selected device
- [ ] Large file transfer doesn't blow up browser memory (streaming chunk reads)
- [ ] Works in Chrome and Firefox (Safari may have File System Access API limitations — document fallback)

---

## Web Phase 5 — WebRTC Cast Receiver

**Goal:** The browser can receive and display a live screen cast from any native Relay device.

**Tasks:**
1. Implement a `RTCPeerConnection` that accepts an incoming offer via the signaling server, completes the ICE handshake, and receives a video track.
2. Render the received video track to a `<video>` element with low-latency playback hints (`video.playsInline = true`, `video.muted = true` for autoplay policy compliance, `video.latencyMode = "realtime"` if available).
3. Build the receiver UI: a full-viewport video player with controls (fullscreen toggle, volume for associated audio, connection quality indicator).
4. Add a WebRTC data channel listener for subtitle cue transport (consumed in Phase 8).
5. Handle browser-specific WebRTC quirks: Safari's limited codec support, Firefox's different ICE handling.

**Deliverables:**
- `/web/src/cast/webrtc-client.ts`
- `/web/src/cast/cast-receiver.ts`
- `/web/src/components/CastViewer.tsx`

**Test Gate:**
- [ ] Web app receives and displays a live cast from at least two native platforms
- [ ] Video plays with low latency (no visible buffering delay beyond WebRTC jitter buffer)
- [ ] Fullscreen mode works and exits cleanly
- [ ] Data channel receives messages alongside the video track
- [ ] Works in Chrome, Firefox, and Safari

---

## Web Phase 6 — Screen Capture & Cast Sender (`getDisplayMedia`)

**Goal:** The browser can capture its own screen/tab/window and cast it to any other Relay device.

**Tasks:**
1. Implement screen capture using `navigator.mediaDevices.getDisplayMedia()`, supporting tab capture, window capture, and full-screen capture (browser presents the choice to the user).
2. Feed the captured `MediaStream` directly into a `RTCPeerConnection` as a video track (no manual encoding needed — the browser handles encoding internally for WebRTC).
3. Optionally capture system audio alongside the video (Chrome supports `audio: true` in `getDisplayMedia` for tab audio).
4. Build the sender UI: a "Start Casting" button with device target picker, a preview thumbnail of what's being captured, a stop button.
5. Handle the browser's capture permission UX: the user must grant access each time (browsers don't persist this permission), so the UI should guide them clearly.

**Deliverables:**
- `/web/src/cast/cast-sender.ts`
- `/web/src/components/CastSender.tsx`
- `/web/src/components/CapturePreview.tsx`

**Test Gate:**
- [ ] Web app successfully casts a tab/window to at least two native platforms
- [ ] Audio capture works in Chrome (where supported)
- [ ] Stopping the capture (via the browser's native "Stop sharing" button or the in-app stop button) cleanly terminates the WebRTC session
- [ ] The preview thumbnail shows what's being captured in real time
- [ ] Works in Chrome, Firefox, and Safari (Safari's `getDisplayMedia` support may be limited — document any gaps)

---

## Web Phase 7 — Signaling Server Integration & NAT Traversal

**Goal:** Robust signaling and connection establishment, including fallback for tricky network setups.

**Tasks:**
1. Implement full signaling protocol support: SDP offer/answer exchange, trickle ICE candidates, session teardown, reconnection after signaling server restart.
2. Add STUN server configuration for ICE candidate gathering (use a public STUN server like Google's as a fallback for NAT traversal — this doesn't route actual data, just helps discover the device's public-facing address on complex networks).
3. Implement connection quality monitoring: track `RTCPeerConnection.getStats()` for packet loss, jitter, round-trip time, and bitrate; expose these in the UI.
4. Handle reconnection: if the WebRTC connection drops (ICE failure, network change), automatically re-negotiate through the signaling server without user intervention.
5. Add connection state indicators in the UI: connecting, connected, reconnecting, failed.

**Deliverables:**
- `/web/src/signaling/signaling-client.ts` (full implementation)
- `/web/src/cast/connection-monitor.ts`
- `/web/src/components/ConnectionStatus.tsx`

**Test Gate:**
- [ ] Signaling server restart during an active session triggers automatic reconnection
- [ ] Connection quality stats are accurate and update in real time
- [ ] STUN-assisted ICE works when the browser is behind a NAT
- [ ] Network change (e.g., WiFi to Ethernet) triggers seamless reconnection
- [ ] All connection states are reflected in the UI indicator

---

## Web Phase 8 — Subtitle Rendering & File-Based Subtitles

**Goal:** Display live and file-based captions when receiving a cast.

**Tasks:**
1. Implement the data channel cue receiver: parse incoming WebVTT-style cues from the data channel and queue them for display.
2. Build the caption renderer: a styled overlay on the `<video>` element showing cues at the correct time, with CSS transitions for smooth appearance/disappearance.
3. Implement SRT/VTT file parsing: load a subtitle file from the user's filesystem and send cues over the data channel when the web app is the cast *source*.
4. Add subtitle settings: font size, color, background opacity, position (top/bottom).
5. Optionally integrate the browser's `SpeechRecognition` API for live transcription when the web app is casting (Chrome supports this; Safari and Firefox do not — document the limitation).

**Deliverables:**
- `/web/src/subtitles/cue-receiver.ts`
- `/web/src/subtitles/subtitle-parser.ts` (SRT + VTT)
- `/web/src/subtitles/speech-transcriber.ts` (optional, Chrome-only)
- `/web/src/components/CaptionOverlay.tsx`
- `/web/src/components/SubtitleSettings.tsx`

**Test Gate:**
- [ ] Live cues from a native device render correctly and in sync with the video
- [ ] SRT and VTT files parse correctly and display properly timed subtitles
- [ ] Caption overlay is legible over both light and dark video content
- [ ] Subtitle settings persist in `localStorage` across page reloads
- [ ] Browser `SpeechRecognition` works in Chrome (with clear fallback message in unsupported browsers)

---

## Web Phase 9 — UI Polish & Progressive Web App

**Goal:** A polished, responsive web app that works well on desktop and mobile browsers.

**Tasks:**
1. Implement responsive design: the app should work on desktop (wide layout with sidebar device list) and mobile (stacked layout with bottom navigation).
2. Add PWA support: `manifest.json`, service worker for offline shell, installable on mobile home screens.
3. Implement dark mode / light mode with system preference detection and manual toggle.
4. Add keyboard shortcuts for desktop: `Ctrl+K` for device search, `Escape` to stop casting, etc.
5. Build a proper landing/onboarding screen: explain what the app does, guide the user to connect to the signaling server.
6. Add smooth animations and transitions: device list updates, transfer progress, cast connection establishment.
7. Ensure accessibility: ARIA labels, keyboard navigation, focus management, screen reader testing.

**Deliverables:**
- `/web/public/manifest.json`
- `/web/src/sw.ts` (service worker)
- `/web/src/components/Layout.tsx` (responsive)
- `/web/src/components/Onboarding.tsx`
- Accessibility audit document

**Test Gate:**
- [ ] App is installable as a PWA on Android Chrome and iOS Safari
- [ ] Layout adapts correctly between desktop (>1024px) and mobile (<768px)
- [ ] Dark mode and light mode render correctly with system preference detection
- [ ] Keyboard navigation works for all major flows
- [ ] Screen reader (VoiceOver, NVDA) can navigate the app and complete core tasks
- [ ] Lighthouse score: Performance >90, Accessibility >90, Best Practices >90

---

## Web Phase 10 — Hardening, Deployment & Release

**Goal:** A production-ready web app deployed to a simple static host (or runnable locally).

**Tasks:**
1. Security review: verify all WebRTC connections use DTLS, no sensitive data in URL parameters, Content Security Policy headers configured, no XSS vectors in the UI.
2. Build optimization: code splitting, tree shaking, asset compression — ensure the production bundle is lean.
3. Configure deployment: the app should be deployable as static files to any HTTPS host (Netlify, Vercel, Cloudflare Pages, or a simple `python -m http.server` with a local cert for LAN-only use).
4. Add a "local mode" setup: a single script that starts both the signaling server and a local HTTPS static server, so a user can run everything on their LAN without any cloud deployment.
5. Cross-browser testing: verify full functionality in Chrome, Firefox, and Safari — document any browser-specific limitations.
6. Write the web-specific section of the README: how to run locally, how to deploy, browser requirements, known limitations.
7. Clean test: open the web app in a fresh browser profile (no prior state), complete the full flow.

**Deliverables:**
- `/web/dist/` — production build
- `/web/scripts/start-local.sh` — one-command local setup (signaling server + HTTPS static server)
- `/web/RELEASE_NOTES.md`
- Cross-browser compatibility matrix

**Test Gate:**
- [ ] Production build loads in under 2 seconds on a local network
- [ ] `start-local.sh` brings up a fully working instance from scratch in one command
- [ ] Full flow works in a fresh Chrome profile with no prior state
- [ ] CSP headers block inline scripts and unsafe-eval (no XSS surface)
- [ ] All security audit checklist items pass
- [ ] Cross-browser matrix: Chrome (full support), Firefox (document gaps), Safari (document gaps)
