# Relay Android — Security Audit (Phase 10)

Date: 2026-06-22
Scope: `core/security`, `feature/discovery`, `feature/cast` (signaling), NSD advertisement.
Method: direct code review of the files cited below, on commit history up to
`063f1dd` (Phase 9). This is a found-issues audit — it documents what the code
actually does, not what it is supposed to do. No claims below are aspirational.

---

## 1. TLS / certificate pinning — cast signaling WebSocket

File: `feature/cast/src/main/kotlin/com/relay/android/feature/cast/SignalingClient.kt`

**Finding: there is no TLS, and no certificate pinning, anywhere in this class.**

- `connect(url, localDeviceId)` (line 48) builds a plain `okhttp3.Request` from
  whatever `url` string is passed in and calls
  `okHttpClient.newWebSocket(request, ...)` (lines 50-51). The `OkHttpClient`
  injected here (constructor at line 38) is the stock client from the DI graph
  with no `CertificatePinner`, no custom `TrustManager`/`SSLSocketFactory`, and
  no enforcement that `url` use the `wss://` scheme rather than `ws://`.
- There is no signaling server implementation anywhere in this repo (confirmed
  by the class doc comment at lines 28-34) for any platform. In practice this
  means whatever local-network signaling endpoint a future server component
  exposes, this client will happily speak unencrypted `ws://` to it if that's
  what the URL says — nothing in `SignalingClient` rejects that.
- Even if `wss://` were used, OkHttp's default trust manager would accept any
  certificate chaining to a system/user CA. On a local network there is no
  realistic CA-issued cert for an mDNS-resolved private IP, so a real
  deployment would need either (a) a self-signed cert + pinning, or (b) to
  accept the local-network TLS is decorative and rely on the
  Keystore-backed pairing handshake (see §2) for the actual trust boundary.

**Current actual state, stated plainly:** the signaling channel has zero
transport-level confidentiality or integrity guarantees today. Anyone on the
same local network/Wi-Fi segment who can intercept traffic to the signaling
endpoint can read and tamper with SDP offers/answers and ICE candidates
in transit (classic on-path WebRTC signaling MITM). This does not by itself
let an attacker join an existing trusted pairing — see §2 — but it can degrade
to denial-of-service (corrupt/drop signaling messages) or a downgrade/redirect
attack if the attacker can also influence ICE candidate exchange to coerce a
relay through an attacker-controlled host.

**Recommendation (concrete):**
1. Require `wss://` and reject `ws://` URLs in `connect()` (fail fast rather
   than silently downgrading).
2. Pin the expected certificate's public key (SPKI hash) via OkHttp's
   `CertificatePinner`, sourced from the same pairing exchange that already
   transmits the remote device's public key (`PairingHandshake`,
   `KeyManager.publicKeyBytes()`) — i.e. derive a self-signed cert/pin from the
   already-trusted device identity key rather than introducing a separate PKI.
3. Until (1)/(2) ship, treat the signaling channel as untrusted transport and
   make sure no secret material (private keys, pairing confirmation codes)
   is ever sent over it — confirmed true today: `SignalingClient` only ever
   sends/receives `relay.Relay.SignalingMessage` (SDP/ICE), never key material.

**Known gap — recorded in Known Limitations below.**

---

## 2. Pairing handshake — replay / spoofing resistance

Files:
- `core/security/src/main/kotlin/com/relay/android/core/security/PairingHandshake.kt`
- `core/security/src/main/kotlin/com/relay/android/core/security/KeyManager.kt`
- `core/security/src/main/kotlin/com/relay/android/core/security/TrustStore.kt`
- `feature/discovery/src/main/kotlin/com/relay/android/feature/discovery/PairingViewModel.kt`

**Finding: no nonce, no timestamp, no challenge-response — the confirmation
code is a deterministic, replayable function of the two static public keys.**

- `PairingHandshake.buildPairingRequest()` (lines 12-24) sends only
  `publicKey`, `deviceId`, `deviceName`, `platform` — no nonce or timestamp
  field exists in this message at all (confirmed against the proto-derived
  builder `relay.pairingRequest { ... }`, which only sets those four fields).
- `PairingHandshake.deriveConfirmationCode(localPublicKey, remotePublicKey)`
  (lines 26-52) computes `SHA-256(min(pubA,pubB) || max(pubA,pubB))`, takes
  the first 3 bytes, and reduces mod 1,000,000 to a 6-digit code. This is
  **pure function of the two long-lived static public keys** — given the same
  two devices, the same code is produced every single time, forever. There is
  no session-specific entropy (no nonce, no random challenge, no timestamp) in
  the inputs.
- `PairingViewModel.startPairing()` (lines 40-48) calls this deterministic
  derivation and shows the user a 6-digit code to compare with the other
  device. `confirmPairing()` (lines 50-70) then calls
  `trustStore.trust(TrustedDevice(...))`, persisting the remote device's
  public key permanently (subject to revocation) — and that's the entire
  trust establishment. There is no signature over a session-specific value
  exchanged or verified anywhere in this flow: `KeyManager.sign()` exists
  (lines 60-66 of `KeyManager.kt`) but `PairingHandshake`/`PairingViewModel`
  never call it. The EC keypair is generated and can sign, but nothing in the
  pairing flow actually produces or checks a signature.

**Concrete consequences:**
- **Replay:** an attacker who has previously observed a legitimate
  `PairingRequest` from device A (e.g. via the unencrypted signaling channel
  in §1, or simply by being a previously-unpaired listener on the LAN) can
  replay that exact `PairingRequest` bytes-for-bytes to device B at a later
  time. Since the derived code depends only on the two static public keys
  (which never change), replaying the same request reproduces the same
  6-digit code device B would have seen originally. This doesn't immediately
  let the attacker impersonate device A without device A's private key (the
  attacker still doesn't possess `privateKey`, so they can't complete any
  step that requires signing — but no step in the current code *does*
  require signing), but it does mean the "out-of-band code comparison" step
  has no freshness guarantee: there is nothing that proves the
  `PairingRequest` device B is looking at was generated *now*, by a device
  that is *currently* present and consenting, as opposed to a recorded
  request from a prior pairing attempt or a request relayed from elsewhere.
- **No proof of possession:** nothing in `buildPairingRequest` or
  `confirmPairing` requires the claimed sender to prove it holds the private
  key corresponding to the asserted `publicKey`. A man-in-the-middle that
  controls the transport (see §1) can substitute its own public key for
  device A's in the `PairingRequest` en route to device B; the 6-digit
  confirmation code that's displayed to the human is computed from whatever
  public key arrived, so a classic SAS (short authentication string) MITM is
  possible if the attacker can also intercept what code device A's user is
  shown (i.e. the security entirely rests on the human visually comparing
  codes on both screens, with no cryptographic channel binding).
- **No expiry:** trust granted via `TrustStore.trust()` has no expiration —
  `pairedAtMillis` is recorded but nothing reads it back to expire trust.

**What's missing, concretely:**
1. A per-session random nonce contributed by each side, mixed into the
   confirmation-code derivation, so the code is different every pairing
   attempt (defeats replay).
2. A signature (using the already-existing `KeyManager.sign()` /
   `Signature.getInstance("SHA256withECDSA")` machinery) over
   `nonceA || nonceB || publicKeyA || publicKeyB`, verified by each side
   before trusting, to prove possession of the private key.
3. A short validity window (e.g. reject pairing completion attempts more
   than ~2 minutes after `buildPairingRequest` was generated) to bound replay
   windows even with a nonce.

**Known gap — recorded in Known Limitations below.**

---

## 3. NSD device advertisement — information disclosure to unauthenticated listeners

File: `feature/discovery/src/main/kotlin/com/relay/android/feature/discovery/NsdDiscovery.kt`

**Finding: the mDNS TXT record is broadcast in cleartext to anyone on the
local network/multicast domain, by design (this is inherent to NSD/mDNS and
is not a bug) — but it is narrowly scoped and contains no secret material.**

`startAdvertising(port)` (lines 33-43) sets exactly these TXT attributes:
- `deviceName` — the user-assigned/device display name (e.g. "Ayush's Pixel")
- `platform` — the literal string `"android"`
- `protocolVersion` — the literal string `"1.0"`

plus the standard mDNS service fields: `serviceName` (set to
`deviceRegistry.localDeviceId` — confirm this is not the same as the device's
hardware identifiers; it's whatever `DeviceRegistry` generates, not reviewed
further here but worth flagging as a follow-up if `localDeviceId` ever became
a persistent hardware-derived ID rather than an app-generated one) and
`port`.

**What is NOT broadcast (confirmed by reading the full `setAttribute` call
list — there are only the three calls above, nothing else):**
- No public key. `KeyManager.publicKeyBytes()` is never passed into
  `NsdServiceInfo`/`setAttribute` anywhere in `NsdDiscovery.kt`. The public
  key is exchanged later, over the (currently unencrypted — see §1) signaling
  or pairing-request channel, not via mDNS.
- No private key material (expected — `KeyManager`'s private key never
  leaves the AndroidKeystore-backed `KeyStore.PrivateKeyEntry`, full stop; it
  isn't exportable even if someone tried).
- No trusted-device list contents (`TrustStore` data is never read by
  `NsdDiscovery`).
- No PII beyond whatever the user chose as their device display name (which
  is itself attacker-controllable/user-controllable input, not something
  derived from contacts, account info, etc., based on what this module reads).

**Residual exposure that is "safe but worth naming":** the `deviceName`
string is shown in plaintext to every device on the LAN/multicast domain,
paired or not, the moment advertising starts. If a user sets their device
name to something sensitive (default Android device names sometimes embed
the owner's full name, e.g. "John Smith's Pixel 8"), that name is now
broadcast network-wide. This is an accepted, inherent trade-off of
discovery-by-design (the same is true of AirDrop, Nearby Share, etc.) and is
not a Relay-specific flaw, but it should be called out as a known exposure
rather than silently assumed safe.

**No code-level recommendation needed here beyond what's in Known
Limitations** — this is working as intended for a local-discovery feature;
the only actionable item is user-facing copy (out of scope for this audit)
noting that the device name is visible to the local network during discovery.

---

## 4. AndroidKeystore key protection settings

File: `core/security/src/main/kotlin/com/relay/android/core/security/KeyManager.kt`

**Finding: reasonable baseline; `setUserAuthenticationRequired` is not set
at all (defaults to `false`), which is appropriate for this use case but
worth stating explicitly rather than assuming.**

- `getOrCreateKeyPair()` (lines 27-53) builds the key via
  `KeyGenParameterSpec.Builder(KEY_ALIAS, PURPOSE_SIGN or PURPOSE_VERIFY)`
  (lines 41-44), `setDigests(DIGEST_SHA256)`, and EC `secp256r1`. There is no
  call to `.setUserAuthenticationRequired(true)` anywhere in the builder
  chain — the spec is built with exactly three calls
  (`setDigests`, `setAlgorithmParameterSpec`, then `.build()`) and nothing
  else. `KeyInfo.isUserAuthenticationRequired` therefore defaults to `false`
  for this key.
- **Why "false" is the reasonable choice here, not a bug:** this key is the
  long-lived per-device *identity* key used to sign pairing-confirmation
  material so that two devices recognize each other across app restarts and
  reboots without prompting for biometrics/PIN on every single use (every
  file transfer / cast session would otherwise need a keystore-auth prompt).
  Requiring user authentication per-use would also block headless/background
  flows (e.g. resuming a transfer while the screen is off). This is a
  legitimate design trade-off, not an oversight — but it does mean: **if the
  device is unlocked (or has no lock screen at all), the identity key is
  usable without any additional authentication gate**, which is consistent
  with the rest of the trust model (trust is established once via the
  human-verified pairing code, not per-operation).
- The key is hardware-backed where available: `isHardwareBacked()` (lines
  68-78) checks `KeyInfo.isInsideSecureHardware` and degrades gracefully
  (returns `false` rather than throwing) if the check itself fails — this is
  purely informational/diagnostic in the current code (not reviewed further
  here whether any caller gates behavior on this signal; worth checking in a
  follow-up if "must be hardware-backed" ever becomes a hard requirement
  rather than a nice-to-have).
- `PURPOSE_SIGN or PURPOSE_VERIFY` only — no `PURPOSE_ENCRYPT`/`DECRYPT`, no
  `PURPOSE_WRAP_KEY`. This is correctly minimal for a signing-only identity
  key.
- No `setInvalidatedByBiometricEnrollment` call — irrelevant since
  `setUserAuthenticationRequired` is false, this setting has no effect either
  way; not a gap.

**No corrective action needed** — current settings are appropriate for the
stated purpose (long-lived signing identity key, not a payload-encryption
key). Flagging as reviewed/confirmed rather than silently assumed.

---

## Known Limitations / Accepted Risks

This list is the honest summary an engineer should read before relying on
Relay's current security posture in any context more adversarial than
"trusted home/office Wi-Fi with no actively malicious LAN peers":

1. **No transport security on the cast signaling channel.** `SignalingClient`
   speaks whatever scheme (`ws://` or `wss://`) the caller gives it, with no
   pinning and no enforcement of TLS. On-path attackers on the same L2/L3
   network segment can read and tamper with SDP/ICE signaling traffic. *Not
   yet mitigated; see §1 recommendation.*
2. **Pairing handshake has no replay protection.** The 6-digit confirmation
   code is a deterministic function of two static public keys with no nonce,
   timestamp, or signature/proof-of-possession step. A network-level
   MITM that can intercept both devices' out-of-band code comparison can
   still attempt a SAS-substitution attack; a recorded `PairingRequest` can
   be replayed without any freshness check rejecting it. *Not yet mitigated;
   see §2 recommendation.*
3. **Device display names are broadcast in cleartext via mDNS to the entire
   local network, paired or not.** This is inherent to local-network
   discovery (same trade-off as AirDrop/Nearby Share) and not unique to
   Relay, but is worth user-facing disclosure. No public keys, private keys,
   or trusted-device-list contents are broadcast — confirmed by code review
   (§3).
4. **No expiry on established trust.** `TrustStore` records `pairedAtMillis`
   but nothing currently reads it to expire or re-verify old pairings.
5. **No physical-device validation of any of the above has been performed
   in this environment** (no Android hardware available — see
   `DEVICE_COMPATIBILITY.md`). This audit is a static code review; it has
   not been validated against a live MITM/replay proof-of-concept on real
   devices.
6. **AndroidKeystore identity key is usable without per-operation user
   authentication** (by design — see §4) — anyone with the device unlocked
   (or an unlocked/no-lock-screen device) can use the identity key for
   signing. This matches the rest of Relay's trust model (one-time
   human-verified pairing, not per-operation re-authentication) but should be
   understood as a deliberate trade-off, not an absence of risk.

None of the above were found to leak private key material, PII beyond a
user-chosen device name, or allow an unpaired device to silently join an
existing trust relationship without at least appearing in the human-facing
pairing-confirmation UI. The primary real risks are (1) and (2) above —
both stem from the same root cause (no authenticated transport/no
session-binding in the handshake) and should be prioritized together if this
app is ever deployed outside of trusted home/office networks.
