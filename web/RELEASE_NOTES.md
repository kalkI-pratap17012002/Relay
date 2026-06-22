# Relay Web App — Release Notes

## v0.1.0 — Phases 1–10 complete

First feature-complete pass of the web client, covering Build Plan Web
Phases 1 through 10.

### What's included

- **Scaffold** (Phase 1): Vite + React + TypeScript, Protobuf types generated from `/protocol/relay.proto` via `ts-proto`, HTTPS dev server.
- **Discovery** (Phase 2): `SignalingRegistryClient` with exponential-backoff reconnect; `DeviceList` UI.
- **Pairing & trust** (Phase 3): ECDSA P-256 keys via Web Crypto + IndexedDB, confirmation-code derivation that matches the Android/iOS/macOS algorithm byte-for-byte, `TrustStore`, pairing UI.
- **File transfer** (Phase 4): Chunked transfer protocol with per-chunk and whole-file SHA-256 verification, resume support, drag-and-drop + file-picker UI.
- **WebRTC cast receiver** (Phase 5): SDP/ICE signaling exchange, video rendering, fullscreen toggle.
- **Cast sender** (Phase 6): `getDisplayMedia` screen capture, device-target picker, capture preview.
- **Signaling/NAT robustness** (Phase 7): STUN config, connection-state forwarding, `getStats()`-based quality monitoring (packet loss, jitter, RTT, bitrate).
- **Subtitles** (Phase 8): SRT/VTT parsing, live cue receiver over the data channel, caption overlay with persisted display settings, optional Chrome-only `SpeechRecognition` transcription.
- **UI polish & PWA** (Phase 9): Theme (light/dark/system), global keyboard shortcuts, onboarding flow, responsive layout, installable PWA manifest + offline app-shell service worker.
- **Hardening & deployment** (Phase 10): CSP headers (blocking inline scripts/`eval`), security review, static-host deployment configs (Netlify/Vercel), one-command local HTTPS server for LAN-only use, this release-notes file, and the cross-browser compatibility matrix.

All nine prior phases were also wired into a real running app shell in this
phase (`src/App.tsx`) — onboarding → device list → transfer/cast/settings
panels — verified by actually starting the dev server and clicking through
every panel in a browser, not just by unit tests in isolation.

### Test coverage

112 automated tests across 39 files (`npm test`). Production build and lint
both pass clean (`npm run build`, `npm run lint`).

### Known limitations

- **No signaling server.** This repo has no live signaling server on any
  platform — it's a deliberate scope decision (see
  `docs/superpowers/plans/2026-06-22-web-phase-1-3.md`). Discovery, pairing,
  transfer, and casting all show correct "offline"/"no devices" states but
  cannot complete end-to-end without a second device and a running
  signaling server, neither of which exist in this environment.
- **Cross-browser testing is desk-research, not a live pass.** See
  `COMPATIBILITY.md` — based on documented browser support, not manual
  verification in real Firefox/Safari installs.
- **Accessibility gaps tracked, not yet closed.** See `ACCESSIBILITY.md` —
  focus trapping on modals, color-contrast checking for user-customizable
  subtitle colors, and a real screen-reader pass are still open.
- **Lighthouse scores not measured** — requires a deployed or `npm run preview`
  instance opened in a real, non-headless browser.

### Bugs found and fixed during this phase's verification pass

- `ConnectionMonitor` used `0` as the "no prior sample" sentinel, which
  collided with a test clock that legitimately started at `0`; switched to
  `undefined`.
- `SignalingRegistryClient`'s reconnect backoff reset to a hardcoded `1000`
  instead of the configured `initialBackoffMs`.
- Service worker registration ran unconditionally in `main.tsx`, including
  in dev mode where `dist/sw.js` doesn't exist — Vite's dev server returned
  its SPA-fallback `index.html` instead, which the browser correctly
  rejected with a MIME-type `SecurityError`. Found by actually loading the
  running app in a browser, not by the unit test suite. Fixed by gating
  registration on `import.meta.env.PROD`.
