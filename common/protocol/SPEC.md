# Relay Wire Protocol Specification

## Overview

Relay is a zero-cloud, local-network-only protocol for device discovery, file transfer, and screen casting across macOS, iOS, Android, and web platforms.

## Protocol Version

`1.0.0`

## Discovery

- **Transport:** mDNS/Bonjour
- **Service Type:** `_relay._tcp`
- **TXT Record Fields:**
  - `id` — unique device identifier (UUID, generated on first launch)
  - `name` — human-readable device name
  - `platform` — one of: `macos`, `ios`, `android`, `web`
  - `version` — protocol version string
  - `caps` — comma-separated capability list: `transfer`, `cast_send`, `cast_receive`, `subtitles`
- **Web Fallback:** Web clients cannot do raw mDNS. They connect to the signaling server's WebSocket device registry, which aggregates mDNS advertisements from native clients.

## Trust Model

- On first launch, each device generates an ECDSA P-256 keypair and a self-signed X.509 certificate, stored in the platform keychain/keystore.
- Pairing uses a TOFU (Trust On First Use) model:
  1. Devices exchange public keys over a plaintext channel.
  2. Both devices derive a 6-digit confirmation code from `SHA-256(sorted(pubkey_a, pubkey_b))[0..3]` displayed as decimal.
  3. The user visually confirms the codes match on both devices.
  4. On confirmation, each device stores the other's certificate as trusted.
- All subsequent connections use mutual TLS with pinned certificates. No connection is possible between unpaired devices.

## File Transfer

- **Chunk size:** 1 MB (1,048,576 bytes)
- **Integrity:** Per-chunk SHA-256 hash, plus whole-file SHA-256 in the manifest
- **Flow:**
  1. Sender transmits a `TransferManifest` with file metadata and total chunk count.
  2. Receiver acknowledges readiness.
  3. Sender streams `TransferChunk` messages sequentially.
  4. Receiver verifies each chunk hash and sends `TransferAck` periodically.
  5. On completion, receiver verifies the whole-file hash.
- **Resume:** On reconnection, receiver sends `TransferResumeRequest` with the last confirmed chunk index. Sender skips already-confirmed chunks.

## Cast (Screen Sharing)

- **Transport:** WebRTC peer connection
- **Video codec:** H.264 (hardware-encoded on all native platforms)
- **Signaling:** `SignalingMessage` Protobuf messages exchanged over the local signaling server's
  WebSocket as **binary frames** (not JSON text) — `SDPMessage`/`ICECandidate` for the handshake,
  plus `CastRequest`/`CastAccept`/`CastReject`/`CastEnd`/`Hangup` for cast invitation lifecycle.
  Every platform must send/parse `SignalingMessage.toByteArray()`/`parseFrom()` (or the
  swift-protobuf equivalent) — a platform that sends JSON text on this channel is not
  spec-compliant and will not interoperate.
- **Adaptive bitrate:** WebRTC's built-in congestion control, supplemented by explicit bitrate requests from the receiver

## Subtitles

- **Transport:** WebRTC data channel alongside the video track
- **Format:** `SubtitleCue` Protobuf messages (binary, via `toByteArray()`/`parseFrom()`), not
  JSON — with start/end timestamps relative to the cast session clock
- **Sources:** Live on-device speech-to-text, or pre-loaded SRT/VTT files
