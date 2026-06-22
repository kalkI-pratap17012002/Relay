# Relay Android — Release Notes

## Version 1.0 (versionCode 1)

Relay is a zero-cloud, local-network-only file-transfer and screen-casting
app. Everything below shipped as part of Phases 1-10 on this branch.

### What's included

- **Discovery (Phase 2 / `feature/discovery`):** NSD (mDNS/DNS-SD,
  `_relay._tcp.`) based device advertisement and discovery on the local
  network, with retry-on-failure and main-thread-safe start/stop handling
  (`NsdDiscovery`).
- **Pairing & identity (Phase 2-3 / `core/security`):** per-device EC
  (`secp256r1`) identity keypair generated and held in the AndroidKeystore
  (`KeyManager`, never exportable), a human-verified 6-digit pairing
  confirmation code (`PairingHandshake`), and a persisted trusted-device list
  (`TrustStore`). See `SECURITY_AUDIT.md` for an honest assessment of this
  flow's current limitations (no replay protection yet).
- **File transfer (Phase 4-5 / `feature:transfer`):** chunked, resumable file
  transfer over the local network, running as a foreground service
  (`TransferService`, `dataSync` foreground service type).
- **Screen capture (Phase 6 / `feature:capture`):** `MediaProjection` +
  `MediaCodec`-based screen capture, running as a foreground service
  (`CaptureService`, `mediaProjection` foreground service type).
- **Screen casting (Phase 7 / `feature:cast`):** WebRTC
  (`io.getstream:stream-webrtc-android`) peer connection setup for streaming
  captured screen video to a paired device, plus a WebSocket-based signaling
  transport (`SignalingClient`) for SDP/ICE exchange.
- **Captions (Phase 8 / `feature:subtitles`):** live speech-to-text
  captioning via `SpeechRecognizer`, SRT/VTT subtitle file loading, caption
  cues carried over the WebRTC data channel, and an in-call caption overlay.
- **Material You & platform polish (Phase 9):** dynamic color theming, a
  Quick Settings tile to start/stop casting, a home-screen widget showing
  live device count, notification channels (registered once at app start),
  adaptive layout (window-size-class aware), accessibility passes (TalkBack),
  and a "request ignore battery optimizations" prompt with dismissal
  persistence.
- **Hardening & release packaging (Phase 10, this release):** R8/ProGuard
  minification + resource shrinking enabled for release builds, a
  conditional/fallback-safe release signing config, a security audit, and
  the release/compliance documentation in this file and its companions
  (`SECURITY_AUDIT.md`, `PLAY_STORE_CHECKLIST.md`, `DEVICE_COMPATIBILITY.md`).

### Generating a release keystore

Relay's release signing config (`app/build.gradle.kts`) never contains real
secrets — it reads four values from Gradle properties (sourced from
`local.properties`, which is gitignored, or from environment variables of the
same name) and falls back to an **unsigned** release build if any are
missing, rather than failing the build:

| Property | Meaning |
|---|---|
| `RELAY_RELEASE_STORE_FILE` | Path to the `.jks`/`.keystore` file (absolute, or relative to the `app/` module directory) |
| `RELAY_RELEASE_STORE_PASSWORD` | Keystore password |
| `RELAY_RELEASE_KEY_ALIAS` | Alias of the signing key inside the keystore |
| `RELAY_RELEASE_KEY_PASSWORD` | Password for that specific key entry |

To generate a new release keystore (one-time, do this once and keep the file
and passwords somewhere safe — losing it means you can never publish an
update to the same Play Store listing again):

```bash
keytool -genkeypair \
  -v \
  -keystore relay-release.jks \
  -alias relay-release \
  -keyalg EC \
  -groupname secp256r1 \
  -validity 10000 \
  -storetype PKCS12
```

(`-keyalg RSA -keysize 4096` is an equally acceptable alternative if your
toolchain/Play Store target requires RSA instead of EC.)

Then add to your **gitignored** `android/local.properties` (do not commit
this file — it already has a `.gitignore` entry):

```properties
RELAY_RELEASE_STORE_FILE=/absolute/path/to/relay-release.jks
RELAY_RELEASE_STORE_PASSWORD=changeit
RELAY_RELEASE_KEY_ALIAS=relay-release
RELAY_RELEASE_KEY_PASSWORD=changeit
```

or export the same four names as environment variables before invoking
Gradle (useful for CI, where secrets are injected as env vars rather than
checked-in files):

```bash
export RELAY_RELEASE_STORE_FILE=/path/to/relay-release.jks
export RELAY_RELEASE_STORE_PASSWORD=...
export RELAY_RELEASE_KEY_ALIAS=relay-release
export RELAY_RELEASE_KEY_PASSWORD=...
```

If none of the above are set, `./gradlew assembleRelease` still succeeds and
produces `app-release-unsigned.apk` — Gradle sync/configuration never fails
due to missing signing material.

### Building the release APK / AAB

```bash
export ANDROID_HOME=/opt/homebrew/share/android-commandlinetools   # or your SDK path
cd android
./gradlew assembleRelease     # -> app/build/outputs/apk/release/app-release[-unsigned].apk
./gradlew bundleRelease       # -> app/build/outputs/bundle/release/app-release.aab (for Play Store)
```

Release builds have `isMinifyEnabled = true` and `isShrinkResources = true`
(R8 + resource shrinking). See `app/proguard-rules.pro` for the keep rules
that were verified by actually building a minified release APK — most
notably the WebRTC (`org.webrtc.**`) keep rule, which is safety-critical
because the native JNI layer reflects into those classes by name.

Verified on this branch: `./gradlew clean assembleRelease assembleDebug
testDebugUnitTest` completes with **BUILD SUCCESSFUL**, all existing unit
tests passing, and produces an unsigned release APK of approximately **45.0
MiB (47,164,700 bytes)** — see `PLAY_STORE_CHECKLIST.md` for analysis of
where that size goes and why an AAB is strongly recommended over a universal
APK for distribution.

### Known Limitations

- **No transport security on the cast signaling WebSocket** and **no replay
  protection in the pairing handshake** — see `SECURITY_AUDIT.md` §1 and §2
  for the full, honest write-up and concrete recommendations. These are
  real, currently-unmitigated gaps, not hypothetical ones.
- **No physical-device validation has been performed.** This build
  environment has no physical Android hardware attached (low-end, mid-range,
  or flagship). Hardware-tier compatibility, battery/thermal behavior under
  sustained casting, and the 1-hour soak test are all pending — see
  `DEVICE_COMPATIBILITY.md` for the matrix structure and what will be filled
  in once hardware is available.
- **DRM-protected content is out of scope.** Relay's screen capture path
  uses `MediaProjection`, which Android itself blocks for DRM-protected
  surfaces (e.g. video from apps that mark their `Surface` as secure) — this
  is platform-level behavior, not a Relay-specific limitation to work around,
  and no attempt is made to bypass it.
- **No signaling server exists in this repo, for any platform.**
  `SignalingClient` defines the correct wire shape and is unit-tested against
  a fake `WebSocket`, but there is nothing for it to talk to in this
  environment or in production today — a real deployment needs a signaling
  endpoint (local-network discovery-advertised, presumably) before WebRTC
  cast sessions can actually establish.
- **A hosted privacy policy URL is required before Play Store submission**
  and has not been created — this is external, non-code work tracked in
  `PLAY_STORE_CHECKLIST.md`; no placeholder/fake policy document has been
  written as part of this phase.
