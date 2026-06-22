# Cross-Browser Compatibility Matrix

Based on each browser's documented support for the APIs this app depends on
(MDN/web platform status), not a live test pass — there's no real browser
available in this environment to drive interactively beyond the headless
Chromium instance used for development smoke-testing (see `ACCESSIBILITY.md`
for the same caveat applied to assistive-tech testing).

| Capability | Chrome / Edge (Chromium) | Firefox | Safari |
|---|---|---|---|
| WebSocket (discovery/signaling) | ✅ Full | ✅ Full | ✅ Full |
| Web Crypto (`SubtleCrypto`, ECDSA P-256) | ✅ Full | ✅ Full | ✅ Full |
| IndexedDB | ✅ Full | ✅ Full | ✅ Full |
| `RTCPeerConnection` / WebRTC data channels | ✅ Full | ✅ Full | ✅ Full (since Safari 11) |
| File System Access API (`showOpenFilePicker`/`showSaveFilePicker`) | ✅ Full | ❌ Not supported | ❌ Not supported — falls back to `<input type="file">` + `Blob`/`URL.createObjectURL` download, per Build Plan Phase 4 |
| `getDisplayMedia` (screen capture) | ✅ Full, incl. tab/window/screen picker | ✅ Full | ⚠️ Partial — macOS Safari 13+ supports it; iOS Safari does not support screen capture at all |
| `getDisplayMedia({ audio: true })` (tab audio capture) | ✅ Supported for tab capture | ❌ Not supported | ❌ Not supported |
| `SpeechRecognition` (live transcription) | ✅ Full (`webkitSpeechRecognition`) | ❌ Not supported | ❌ Not supported |
| Service workers / PWA install | ✅ Full, installable | ✅ Full, installable (desktop) | ⚠️ Partial — service workers work; "Add to Home Screen" install flow differs from the standard PWA install prompt and has historically lagged in manifest feature support |
| `prefers-color-scheme` (theme detection) | ✅ Full | ✅ Full | ✅ Full |

## How gaps are handled in this codebase

- `speech-transcriber.ts`'s `isSpeechRecognitionSupported()` feature-detects before use; `SpeechTranscriber.start()` returns `false` instead of throwing when unsupported, and the UI is expected to show a fallback message (Build Plan Phase 8 requirement) rather than crash.
- `cast-sender.ts` always requests `{ video: true, audio: <option> }` — on browsers without tab-audio support, the browser itself ignores the unsupported `audio` constraint rather than the app needing special-case logic.
- File transfer (`transfer-manager.ts`) operates on `File`/`Blob`/`ReadableStream`, which are universally supported; only the *picker* UI (drag-and-drop vs. File System Access API) varies, and `TransferZone.tsx` always offers the universally-supported `<input type="file">` path alongside drag-and-drop.

## Honest caveat

This matrix reflects platform documentation, not a live Chrome/Firefox/Safari
test pass — that requires real browser installs and manual interaction this
environment doesn't have. Before shipping, run the actual app (via
`npm run dev` or `./scripts/start-local.sh`) in each browser and confirm:

1. Onboarding → device list → transfer/cast/settings panels all render.
2. Pairing confirmation codes match across two real devices.
3. A real file transfer completes with a SHA-256 match.
4. A real cast session establishes and the receiver renders video.

(1) and parts of (2)-(4) that don't require a second device are covered by
this repo's automated test suite; the rest needs the signaling server this
phase explicitly does not include, plus a second physical/virtual device.
