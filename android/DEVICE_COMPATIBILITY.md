# Relay Android — Device Compatibility Matrix

**Status: Pending — no physical Android hardware is available in this build
environment.** This file establishes the matrix structure and columns so it
can be filled in directly once physical devices are available; no row below
contains fabricated or estimated data. Do not treat any blank/"Pending" cell
as a passing result — it means "not yet tested," not "tested and fine."

This mirrors how Phases 1-9 documented other hardware/device-dependent gates
that could not be exercised in a build-only environment (NSD round-trips
between two real devices, live MediaProjection capture, real WebRTC peer
connection establishment across two devices, STT accuracy against real
speech, dynamic color on a real OEM skin, TalkBack screen-reader behavior) —
this matrix is the Phase 10 continuation of that same honest pending-state
pattern, not a new gap introduced here.

## Matrix

| Device tier | Device model | Android version | Capture works? | Encode FPS / quality | Battery drain (30 min cast) | Thermal throttling observed? | Notes |
|---|---|---|---|---|---|---|---|
| Low-end (2 GB RAM) | Pending — no hardware available | Pending | Pending | Pending | Pending | Pending | Pending — requires physical hardware not available in this environment. |
| Mid-range | Pending — no hardware available | Pending | Pending | Pending | Pending | Pending | Pending — requires physical hardware not available in this environment. |
| Flagship | Pending — no hardware available | Pending | Pending | Pending | Pending | Pending | Pending — requires physical hardware not available in this environment. |

Additional pending hardware-dependent gates (not part of the per-device
matrix above, but tracked here since they share the same blocker):

| Test | Status |
|---|---|
| Hardware tier testing (3 tiers above) | Pending — requires physical hardware not available in this environment. |
| Battery / thermal profiling under sustained cast | Pending — requires physical hardware not available in this environment. |
| 1-hour soak test (continuous cast + transfer) | Pending — requires physical hardware not available in this environment. |
| Two-device NSD discovery + pairing round-trip on real Wi-Fi | Pending — requires physical hardware not available in this environment. |
| Two-device WebRTC peer connection establishment (real network, real signaling endpoint) | Pending — requires physical hardware not available in this environment. |
| MediaProjection capture on a real OEM ROM (capture permission flow, secure-surface blocking behavior) | Pending — requires physical hardware not available in this environment. |
| Live STT captioning accuracy against real speech / real microphones | Pending — requires physical hardware not available in this environment. |
| Material You dynamic color on real OEM skins (Pixel vs. Samsung One UI vs. others) | Pending — requires physical hardware not available in this environment. |
| TalkBack / screen-reader manual walkthrough | Pending — requires physical hardware not available in this environment. |

## What WILL be filled in once hardware is available

For each device tier row, once physical hardware is on hand:

- **Device model / Android version:** exact model string (e.g. "Pixel 4a",
  "Android 13") and OEM skin/build fingerprint.
- **Capture works?:** Yes/No/Partial — whether `MediaProjection` consent,
  `CaptureService` foreground-service start, and actual frame capture all
  succeed end-to-end on that device.
- **Encode FPS / quality:** observed `MediaCodec` encoder output frame rate
  and a qualitative note on visible artifacting/quality at the negotiated
  bitrate, captured during an active cast session.
- **Battery drain (30 min cast):** percentage-point battery drop over a
  continuous 30-minute screen-cast session, measured via `dumpsys
  batterystats` or the Settings battery-usage screen, starting from a
  consistent state (e.g. 100% → X%, screen-on, Wi-Fi only, no charger
  attached).
- **Thermal throttling observed?:** Yes/No, cross-referenced against
  `PowerManager.getCurrentThermalStatus()` (API 29+) readings taken during
  the same 30-minute session, plus any visible encoder bitrate/frame-rate
  degradation correlated with thermal state changes.
- **Notes:** anything device-specific — OEM background-process killing
  behavior affecting the foreground services, OEM-specific MediaProjection
  permission dialog quirks, Doze/App Standby interactions with the battery
  optimization prompt from Phase 9, etc.

The 1-hour soak test and two-device round-trip tests will be run as their
own pass/fail entries (not per-tier) once at least two physical devices
(any tier) are available simultaneously, since they require two devices on
the same Wi-Fi network rather than a single device in isolation.
