package com.relay.android.feature.subtitles

import javax.inject.Inject
import javax.inject.Singleton

/** App-level model for a single subtitle cue, decoupled from the generated proto type so callers
 * (ViewModels, UI) don't need to depend on `relay.Relay.SubtitleCue` directly. */
data class SubtitleCueModel(
    val startTimeMs: Long,
    val endTimeMs: Long,
    val text: String,
    val language: String
)

/**
 * Encodes/decodes [SubtitleCueModel] to/from the wire-format `relay.SubtitleCue` protobuf bytes
 * sent over the "relay-subtitles" WebRTC data channel (see CastSender.sendSubtitleCueBytes /
 * CastReceiver.incomingSubtitleBytes in `:feature:cast`, Phase 7).
 *
 * `SubtitleCue.start_time_ms`/`end_time_ms` are proto3 `uint64`. The lite Kotlin codegen used by
 * this repo (see core/proto/build.gradle.kts — `option("lite")` for both the java and kotlin
 * builtins) maps `uint64` to a plain Kotlin `Long` (no `ULong`/unsigned wrapper), the exact same
 * pattern already used for `TransferManifest.file_size` (also `uint64`) in
 * feature/transfer/TransferManager.kt. We follow that pattern here instead of guessing at a ULong
 * API that doesn't exist in this codegen.
 */
@Singleton
class CueTransport @Inject constructor() {
    fun encode(cue: SubtitleCueModel): ByteArray {
        val proto = relay.subtitleCue {
            startTimeMs = cue.startTimeMs
            endTimeMs = cue.endTimeMs
            text = cue.text
            language = cue.language
        }
        return proto.toByteArray()
    }

    /** Returns null (rather than throwing) on malformed bytes so a single corrupt data-channel
     * message can't crash the receive pipeline. */
    fun decode(bytes: ByteArray): SubtitleCueModel? {
        return try {
            val proto = relay.Relay.SubtitleCue.parseFrom(bytes)
            SubtitleCueModel(
                startTimeMs = proto.startTimeMs,
                endTimeMs = proto.endTimeMs,
                text = proto.text,
                language = proto.language
            )
        } catch (e: Exception) {
            null
        }
    }
}
