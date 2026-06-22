# Relay Android — Play Store / Sideload Compliance Checklist

This is a working checklist for Play Store submission readiness as of Phase
10 (1.0). Items are marked Done / Gap / External based on what was actually
verified against the code and build output — not assumed.

## 1. Target API level compliance

- `app/build.gradle.kts`: `compileSdk = 35`, `targetSdk = 35`.
- Play Store's current new-app/update policy requires targeting an API level
  within one year of the latest major Android release at submission time.
  API 35 (Android 15) is the current target level as of this writing (2026),
  so **targetSdk = 35 meets the requirement today**. Re-check this annually —
  Play Store enforces a rolling minimum targetSdk and this will need bumping
  again well before this exact value goes stale.
- `minSdk = 29` (Android 10) — reasonable floor, no compliance issue.

**Status: Done** (verify again at next Android major release / before next
submission, since the bar moves every year).

## 2. Required permissions — declared vs. runtime-rationale UX

Declared in `app/src/main/AndroidManifest.xml`:

| Permission | Runtime request? | Rationale UX? | Notes |
|---|---|---|---|
| `INTERNET` | N/A (normal) | N/A | Not a runtime/dangerous permission. |
| `ACCESS_NETWORK_STATE` | N/A (normal) | N/A | |
| `ACCESS_WIFI_STATE` | N/A (normal) | N/A | |
| `CHANGE_WIFI_MULTICAST_STATE` | N/A (normal) | N/A | Needed for NSD/mDNS multicast. |
| `CHANGE_NETWORK_STATE` | N/A (normal) | N/A | |
| `NEARBY_WIFI_DEVICES` (API 33+, `neverForLocation`) | **Yes** — `MainActivity.onCreate()` calls `requestNearbyWifiPermission.launch(...)` unconditionally on every launch when `SDK_INT >= TIRAMISU` (line ~166) | **No rationale dialog shown before the system prompt.** | Gap — see below. |
| `FOREGROUND_SERVICE` | N/A (normal) | N/A | |
| `FOREGROUND_SERVICE_DATA_SYNC` | N/A (normal, but foreground service type) | N/A | Declared and used by `TransferService` (`android:foregroundServiceType="dataSync"`) — matches. |
| `FOREGROUND_SERVICE_MEDIA_PROJECTION` | N/A (normal, but foreground service type) | N/A | Declared and used by `CaptureService` (`android:foregroundServiceType="mediaProjection"`) — matches. |
| `POST_NOTIFICATIONS` (API 33+) | **No runtime request found anywhere in `app/src/main/kotlin`.** | N/A | **Gap — see below.** |
| `RECORD_AUDIO` | **Yes** — `requestRecordAudioPermission.launch(...)`, gated behind the "Enable Live Captions" UI action | **Yes** — `showRecordAudioRationale` AlertDialog ("Microphone access... Audio is processed locally and never leaves your device"), shown before the system prompt fires | Done — this is the model the other two permissions should follow. |
| `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` | Special permission (launches Settings intent, not a runtime grant dialog) | Phase 9 battery prompt with documented dismissal persistence | Done, per Phase 9 commit history. |

**Gaps found (real, not hypothetical):**

1. **`NEARBY_WIFI_DEVICES` is requested with no rationale shown first.**
   `MainActivity.onCreate()` fires the system permission dialog immediately
   on app launch (every launch, not just first run) with no explanatory UI
   beforehand, unlike the `RECORD_AUDIO` flow which has a proper
   AlertDialog-based rationale. This still functions and is not a Play
   Store submission *blocker* by itself, but it diverges from the same
   app's own established pattern for `RECORD_AUDIO` and from Play Store's
   permissions best-practice guidance (show rationale before requesting
   dangerous-adjacent runtime permissions, especially ones requested
   unconditionally at every cold start).
2. **`POST_NOTIFICATIONS` is declared in the manifest but never requested at
   runtime anywhere in `app/src/main/kotlin`.** On API 33+, without a runtime
   grant, the foreground-service notifications `TransferService` and
   `CaptureService` post (required for those foreground service types to
   stay alive without being killed) will silently not be shown to the user
   even though the services keep running — this is a real UX gap (users
   running a screen-cast or file-transfer foreground service today, on a
   fresh API 33+ install, likely won't see the associated notification at
   all unless the permission is otherwise granted). This should be requested
   at an appropriate moment (e.g. before starting `CaptureService`/
   `TransferService` for the first time) before this ships broadly.

**Status: Gap** — functional but not best-practice; recommend addressing the
two items above before wide release (not strictly a Play Store *rejection*
risk on their own, since both permissions degrade gracefully rather than
crashing, but they are real UX/compliance debt).

## 3. Privacy policy

Play Store requires a hosted, publicly-accessible privacy policy URL
declared in the Play Console listing for any app that requests
runtime/dangerous permissions or handles user data (Relay does both:
`RECORD_AUDIO`, local network device names, locally-stored trusted-device
public keys).

**This has not been created and is explicitly out of scope for this
phase** — it is external, non-engineering work (legal/product-owned, hosted
outside this repo) and no placeholder/fake policy document has been written
here. Action item for whoever owns the Play Console listing: author and host
a privacy policy covering what Relay actually does (local network discovery
broadcasts a device name; pairing exchanges public keys; speech-to-text
captioning runs on-device with no audio leaving the device per the existing
in-app rationale copy; no telemetry/analytics SDKs are present in this
codebase as of Phase 10) before submitting to Play Console.

**Status: External — not started.**

## 4. APK size

Measured directly from this build environment:

```
app/build/outputs/apk/release/app-release-unsigned.apk: 47,164,700 bytes (~45.0 MiB / 47.2 MB)
```

Built via `./gradlew clean assembleRelease` with `isMinifyEnabled = true` and
`isShrinkResources = true` (Phase 10 change — was previously unminified at
phase start).

**This exceeds the build plan's 30MB-before-asset-download test gate.**
Breaking down the unsigned release APK contents (`unzip -l`), the
overwhelming majority of the size is WebRTC's native libraries shipped for
*all four* ABIs simultaneously:

| Entry | Size |
|---|---|
| `lib/x86_64/libjingle_peerconnection_so.so` | 12.2 MB |
| `lib/x86/libjingle_peerconnection_so.so` | 11.8 MB |
| `lib/arm64-v8a/libjingle_peerconnection_so.so` | 11.0 MB |
| `lib/armeabi-v7a/libjingle_peerconnection_so.so` | 6.3 MB |
| `classes.dex` (post-R8) | 3.3 MB |
| everything else (resources, protobuf descriptors, okhttp, etc.) | ~2.6 MB combined |

The four WebRTC native libraries alone account for **~41.3 MB of the 47.2 MB
total** — i.e. the app's actual Kotlin/Java/resource footprint is small
(~6 MB after R8 shrinking); the size problem is entirely about shipping a
universal APK with every ABI's native WebRTC build inside one file.

**Concrete recommendation:** distribute via **Android App Bundle**
(`./gradlew bundleRelease` → `app/build/outputs/bundle/release/app-release.aab`)
rather than a universal APK. Play Store's app-bundle delivery automatically
splits native libraries per-ABI, so any individual device only downloads the
~11-12 MB matching its own architecture rather than all four — bringing the
real per-device download size to roughly **(6 MB shared code/resources + ~11
MB single-ABI native lib) ≈ 17 MB**, which is under the 30 MB gate. The
*universal APK* (only relevant for sideloading/non-Play distribution) will
remain over 30MB by design as long as it bundles all four ABIs; that's
expected and acceptable for the sideload path, but Play Store submissions
should always go through `bundleRelease`, not `assembleRelease`, for this
reason.

**Status: Gap when measured as a universal APK (47.2 MB > 30 MB gate); not
re-verified as an AAB per-device download size in this environment (bundletool
device-spec extraction was not run) — recommend doing so before final
sign-off, but the arithmetic above (single-ABI lib swap) makes a sub-30MB
per-device download highly likely.**

## Summary

| Item | Status |
|---|---|
| targetSdk 35 compliance | Done |
| Permission declarations match foreground service types | Done |
| RECORD_AUDIO runtime rationale | Done |
| NEARBY_WIFI_DEVICES runtime rationale | Gap — no rationale shown |
| POST_NOTIFICATIONS runtime request | Gap — never requested |
| Privacy policy | External — not started |
| APK size (universal APK) | Gap — 47.2 MB > 30 MB gate; mitigated by switching Play distribution to AAB (not yet re-measured as AAB) |
