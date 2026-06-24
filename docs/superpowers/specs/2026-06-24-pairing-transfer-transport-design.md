# Pairing + File Transfer Network Transport — Design

**Date:** 2026-06-24
**Author:** Ayush Kumar (with Claude)
**Status:** Approved, ready for implementation plan

## Background

Live testing of the macOS app and a real Android device (Nothing Phone
A059, Android 16) on the same WiFi network confirmed that discovery works
correctly in both directions (Bonjour ↔ NSD via `_relay._tcp`), but pairing
and file transfer do not work at all. Tracing the code revealed why:
every individual piece — discovery, ECDSA P-256 identity + self-signed
X.509 cert generation, the pairing UI, file chunking/checksumming/resume
state, `TrustStore` — is built and unit-tested in isolation on both
platforms, but the actual peer-to-peer socket layer that connects them was
never wired up. Specifically:

- **macOS** [`PairingHandshake.swift`](../../../macos/Sources/RelayApp/Security/PairingHandshake.swift):
  `initiatePairing()` sets state to `.waitingForPeer` and starts a 60s
  timeout. It never opens a connection. `receiveRemotePublicKey()` is only
  ever called from the test-only `simulateIncomingPairing()`.
- **macOS** [`BonjourBrowser.swift:63`](../../../macos/Sources/RelayApp/Network/BonjourBrowser.swift):
  every discovered device gets `host: name` (the raw Bonjour instance-name
  string, not an address) and `port: 0`.
- **macOS** [`BonjourAdvertiser.swift:62`](../../../macos/Sources/RelayApp/Network/BonjourAdvertiser.swift):
  `newConnectionHandler = { connection in connection.cancel() }` — the
  listener exists only to register the Bonjour service name; it drops
  every connection instantly.
- **Android** [`PairingViewModel.kt:40`](../../../android/feature/discovery/src/main/kotlin/com/relay/android/feature/discovery/PairingViewModel.kt):
  `startPairing(device, remotePublicKey)` requires the caller to already
  have the remote public key. Nothing in the codebase calls it with a real
  one.
- **Android** [`DeviceListViewModel.kt:18`](../../../android/feature/discovery/src/main/kotlin/com/relay/android/feature/discovery/DeviceListViewModel.kt):
  `ServerSocket(0)` explicitly commented "never accepted on... mirroring
  BonjourAdvertiser's dummy NWListener."
- **Android** [`MainActivity.kt:147`](../../../android/app/src/main/kotlin/com/relay/android/MainActivity.kt):
  "There is no working network transport yet (Phase 7/8 wires the wire
  protocol over the TLS sockets that core/security already prepares)."
- **Android** [`DeviceListScreen.kt:82-101`](../../../android/app/src/main/kotlin/com/relay/android/ui/DeviceListScreen.kt):
  `DeviceRow` has no `onClick` — tapping a discovered device does nothing.
- **Android** [`TransferManager.kt`](../../../android/feature/transfer/src/main/kotlin/com/relay/android/feature/transfer/TransferManager.kt):
  zero references to sockets/TLS/network — purely local disk chunking and
  resume-state bookkeeping.

`RELEASE_NOTES.md` claims "Phases 1-10 shipped," but the code is explicit
in its own comments that the transport layer was deferred. This design
closes that gap for **pairing** and **file transfer** (cast/WebRTC
signaling is a separate, already-partially-built transport and is
explicitly out of scope here, aside from leaving a parallel settings
toggle in place for consistency).

## Goals

- A real pairing handshake: two devices can discover each other, exchange
  public keys over the network, both display the same 6-digit
  confirmation code, and accept/reject produces a persisted `TrustStore`
  entry on both sides.
- A real file transfer: once paired, a file dragged/picked on one device
  is sent over the network and arrives byte-identical (whole-file SHA-256
  verified) on the other, reusing the existing chunking/resume code.
- Independent on/off control over whether a device accepts incoming file
  transfers vs. incoming casts, without needing to rearchitect discovery.

## Non-goals

- Implementing or wiring the cast/WebRTC transport (already separately
  underway on Android via `SignalingClient`; not started on macOS).
- iOS or web implementations (this design covers macOS ↔ Android, the two
  platforms with hardware available to test against right now). The same
  approach extends to iOS later since it shares `RelayShared` patterns
  conceptually with macOS, and to web via the existing signaling-registry
  fallback — both are follow-up work.
- Replay-protection hardening of the pairing handshake (tracked already in
  `SECURITY_AUDIT.md` as a known limitation; unchanged by this design).

## Architecture

### Ports and connection model

Two fixed, well-known TCP ports are added as shared constants
(`RelayConstants.pairingPort`, `RelayConstants.transferPort` — mirrored in
both `common/shared/RelayShared` for macOS/iOS and an Android equivalent
constants object). Each device runs up to three independent listeners:

| Listener | Port | Lifecycle |
|---|---|---|
| Pairing | `pairingPort` (fixed) | Always bound while the app/discovery is running. No toggle. |
| Transfer | `transferPort` (fixed) | Bound iff "Allow receiving files" is on (default on). |
| Cast signaling | (existing/separate mechanism) | Bound iff "Allow receiving casts" is on (default on). Not implemented here — see Non-goals. |

The existing single `_relay._tcp` mDNS/NSD advertisement is unchanged —
discovery's only job stays "find this device's current IP." Once an IP is
known, pairing dials `(ip, pairingPort)` directly; transfer dials
`(ip, transferPort)`. No `.proto` or TXT-record changes are needed since
both ports are fixed constants known to every client, not discovered.

This replaces the existing dummy listeners (macOS `BonjourAdvertiser`'s
auto-cancel `NWListener`; Android's never-accepted `ServerSocket(0)` in
`DeviceListViewModel`) — those were reserving a port purely to satisfy the
DNS-SD SRV record; with fixed ports that reservation is no longer needed,
so that code is deleted rather than kept alongside the new real listeners.

### Wire framing

Each connection is a plain stream of frames:

```
[4-byte big-endian length][protobuf message bytes]
```

sequenced exactly per the flow already documented in
[`SPEC.md`](../../../common/protocol/SPEC.md):

- Pairing: `PairingRequest` → `PairingResponse` → (local SAS display/user
  confirm) → `PairingConfirmation`.
- Transfer: `TransferManifest` → `TransferAck` (readiness) →
  `TransferChunk` × N (with periodic `TransferAck`) → final whole-file
  verification. `TransferResumeRequest` on reconnection, per spec.

No envelope/type-tag byte is needed beyond this — the fixed, separate
ports already disambiguate which protocol a connection speaks, and each
listener only ever expects its own message sequence.

### Identity / TLS

Both platforms already generate a real ECDSA P-256 keypair + self-signed
X.509 certificate:

- macOS `KeyManager.swift` hand-builds a DER-encoded X.509 cert, but
  stores the key and cert as opaque `kSecClassGenericPassword` blobs —
  not retrievable as a `SecIdentity`, which `Network.framework`'s TLS
  options require for the local side of a TLS connection.
- Android's `AndroidKeyStore` entry already carries an auto-generated
  self-signed cert (`KeyStore.PrivateKeyEntry.certificate`), but
  `KeyManager.kt` never exposes it, and nothing builds an `SSLContext`
  from it.

**Changes required:**

- **macOS:** change `storePrivateKey`/`storeCertificate` to use
  `kSecClassKey` / `kSecClassCertificate` (matching label/application tag)
  instead of generic-password items, so the Keychain auto-pairs them into
  a queryable `SecIdentity` (via `kSecClassIdentity` lookup). Existing
  keychain items from earlier dev runs are deleted and regenerated — there
  is no real paired-device population yet to migrate.
- **Android:** add a small custom `X509ExtendedKeyManager` in
  `core/security` wrapping the existing `KeyStore.PrivateKeyEntry`,
  used to build an `SSLContext` for both client and server sockets.

**Pairing connections** use this identity for transport encryption but
skip peer verification entirely (macOS:
`sec_protocol_options_set_verify_block` always-accept; Android: a
trust-all `X509TrustManager`) — there is nothing to pin yet, and per
`SPEC.md`'s TOFU model the actual security property comes from the human
visually comparing the 6-digit SAS code, not the channel. This is a
deliberate, documented deviation from `SPEC.md`'s literal "plaintext
channel" wording for pairing (the user requested encrypting pairing too);
`SPEC.md` will be updated to describe pairing as "opportunistic TLS,
unauthenticated" rather than plaintext.

**Transfer connections** require real mutual authentication: the server
side compares the client's presented certificate (or its public key/hash)
against the pinned entry in `TrustStore` for that `deviceId`, and rejects
the connection before reading any application data if there's no match —
this is what "no connection possible between unpaired devices" (per spec)
actually becomes in code, rather than being aspirational text.

### Settings toggles

Two independent switches, default **on**, added to each platform's
existing settings surface (macOS `SettingsView.swift`; Android — new
section near `TrustedDevicesScreen`):

- **"Allow receiving files"** — owns the transfer listener's bind/unbind.
  On Android this maps onto starting/stopping the existing
  `TransferService` foreground service. On macOS it drives a new
  `TransferServer` object's lifecycle directly (no service concept on
  macOS) — bound/unbound regardless of which tab is currently open, so
  incoming transfers work no matter where the user is in the app.
  Persisted (`UserDefaults` / `SharedPreferences`) so the choice survives
  restart.
- **"Allow receiving casts"** — same pattern, wired to whatever
  cast-listener mechanism lands later. Not implemented in this round; the
  switch and its persisted state are added now so the UI and toggle
  plumbing are in place when cast transport work happens, but it has no
  effect yet.

Both toggles are independent of each other and of the pairing listener,
which always stays on while the app is running.

### UI wiring

- **macOS:** `PairingHandshake.initiatePairing()` gains a real outbound
  TCP+TLS connect to `(device.host, pairingPort)`, sends `PairingRequest`,
  and awaits `PairingResponse`. A new always-running pairing listener
  (started alongside discovery) accepts inbound connections, parses
  `PairingRequest`, and routes it into `receiveRemotePublicKey()` —
  replacing the current situation where that method is reachable only
  from test code. `BonjourBrowser.parseDevice` is fixed to resolve a real
  IP (see Background) instead of fabricating `host`/`port`.
- **Android:** `DeviceRow` becomes clickable, invoking a new connector
  that dials `(device.host, pairingPort)`, sends `PairingRequest`, and
  feeds the response into `PairingViewModel.startPairing()` instead of
  requiring a pre-supplied key. A minimal state-based navigation entry
  (matching the existing `Screen` enum pattern in `MainActivity.kt`) makes
  `PairingDialog` reachable, which today is built but never shown.

### Error handling

- **Connection refused / unreachable** (peer app not running, firewall):
  surfaced as "Failed to connect" in the pairing/transfer UI; no retry
  loop beyond what already exists for discovery.
- **TLS handshake failure:** surfaced as a generic connection error;
  logged with enough detail to distinguish "peer unreachable" from
  "peer rejected handshake" during development.
- **Pairing rejected by remote:** `PairingConfirmation.accepted = false` —
  UI shows "Pairing rejected," no `TrustStore` entry written.
  **Pairing timeout:** unchanged existing 60s timeout, now meaningful
  since a real network attempt is happening underneath it.
- **Transfer from an untrusted/unpinned cert:** connection is closed
  before any `TransferManifest` is read; surfaced as "Untrusted device" —
  this must never silently fall back to accepting the data.

## Testing plan

Verified live against the actual hardware already in hand for this
session (macOS app + Nothing Phone A059 over real WiFi, not simulators):

1. Real pairing: tap "Pair" on one device, confirm the same 6-digit code
   renders on both screens, accept on both, confirm `TrustStore`/
   `TrustedDevicesScreen` shows the paired device — including after
   force-quitting and relaunching both apps (trust persists).
2. Reject path: initiate pairing, reject on the receiving side, confirm
   no trust is recorded and both sides return to idle cleanly.
3. Real file transfer: send a file from macOS → Android and Android →
   macOS, confirm the received file's SHA-256 matches the source exactly.
4. Settings toggles: turn off "Allow receiving files" on one device,
   confirm a transfer attempt to it fails cleanly (connection
   refused/listener not bound) rather than hanging; turn it back on and
   confirm transfer succeeds again.
5. Untrusted-device rejection: manually clear one device's `TrustStore`
   entry after pairing and confirm a transfer attempt from the
   now-unpinned peer is rejected rather than silently accepted.

Results get folded into `android/DEVICE_COMPATIBILITY.md`'s
previously-"Pending" rows for two-device NSD/pairing round-trip, since
this is exactly the gate that row was waiting on.
