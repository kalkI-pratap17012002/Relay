package com.relay.android.feature.capture

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * NOTE on scope: MediaCodec, MediaFormat, and Surface are real Android framework classes backed
 * by android.jar's unit-test stubs ("Stub!" on any real invocation, even with
 * isReturnDefaultValues=true for static factory methods like MediaFormat.createVideoFormat()).
 * They cannot be constructed/exercised in a plain JVM unit test — this module uses plain JUnit
 * only, no Robolectric (consistent with the rest of feature/capture's test setup, see
 * MediaProjectionCaptureTest's class doc for the same limitation applied to ImageReader/
 * VirtualDisplay/MediaProjection).
 *
 * That means createInputSurface(), the output-reading loop, and the live MediaCodec interactions
 * inside setBitrate()/requestKeyFrame()/stop() (the on-success branches) cannot be exercised here
 * — verifying those end-to-end requires an instrumented test on a real device or emulator
 * (tracked as a device-gated follow-up, same category as prior phases' device-only verification
 * items, e.g. soak tests / confirming the selected codec is actually hardware-backed).
 *
 * What IS exercisable on the plain JVM, and is tested below:
 *  - EncodedFrame.equals()/hashCode() correctly compare/hash the ByteArray `data` field by
 *    content (contentEquals/contentHashCode), not by reference — same pattern bug class as
 *    TrustedDevice in core/security.
 *  - isHardwareCodec()'s naming heuristic.
 *  - setBitrate()/requestKeyFrame()/stop() are safe no-ops when `codec` is null (i.e. before
 *    createInputSurface() has ever been called) — these branches return early via `?: return`
 *    without touching any framework object.
 */
class HardwareEncoderTest {

    // --- EncodedFrame.equals()/hashCode() ---

    @Test
    fun `EncodedFrame equals compares data by content, not reference`() {
        val a = EncodedFrame(byteArrayOf(1, 2, 3), presentationTimeUs = 100L, isKeyFrame = true)
        val b = EncodedFrame(byteArrayOf(1, 2, 3), presentationTimeUs = 100L, isKeyFrame = true)

        // Distinct array instances with identical content must compare equal.
        assertNotEquals(System.identityHashCode(a.data), 0) // sanity: arrays are real objects
        assertTrue(a.data !== b.data)
        assertEquals(a, b)
    }

    @Test
    fun `EncodedFrame hashCode is consistent with equals for content-equal data`() {
        val a = EncodedFrame(byteArrayOf(9, 8, 7), presentationTimeUs = 42L, isKeyFrame = false)
        val b = EncodedFrame(byteArrayOf(9, 8, 7), presentationTimeUs = 42L, isKeyFrame = false)

        assertEquals(a.hashCode(), b.hashCode())
    }

    @Test
    fun `EncodedFrame not equal when data content differs`() {
        val a = EncodedFrame(byteArrayOf(1, 2, 3), presentationTimeUs = 100L, isKeyFrame = true)
        val b = EncodedFrame(byteArrayOf(1, 2, 4), presentationTimeUs = 100L, isKeyFrame = true)

        assertNotEquals(a, b)
    }

    @Test
    fun `EncodedFrame not equal when presentationTimeUs differs`() {
        val a = EncodedFrame(byteArrayOf(1, 2, 3), presentationTimeUs = 100L, isKeyFrame = true)
        val b = EncodedFrame(byteArrayOf(1, 2, 3), presentationTimeUs = 200L, isKeyFrame = true)

        assertNotEquals(a, b)
    }

    @Test
    fun `EncodedFrame not equal when isKeyFrame differs`() {
        val a = EncodedFrame(byteArrayOf(1, 2, 3), presentationTimeUs = 100L, isKeyFrame = true)
        val b = EncodedFrame(byteArrayOf(1, 2, 3), presentationTimeUs = 100L, isKeyFrame = false)

        assertNotEquals(a, b)
    }

    @Test
    fun `EncodedFrame equals is reflexive and handles non-EncodedFrame other`() {
        val a = EncodedFrame(byteArrayOf(1), presentationTimeUs = 0L, isKeyFrame = false)
        assertEquals(a, a)
        assertFalse(a.equals("not a frame"))
        assertFalse(a.equals(null))
    }

    // --- isHardwareCodec() heuristic ---

    @Test
    fun `isHardwareCodec returns true for a real Qualcomm hardware codec name`() {
        assertTrue(HardwareEncoder.isHardwareCodec("c2.qti.avc.encoder"))
    }

    @Test
    fun `isHardwareCodec returns false for the AOSP software OMX fallback`() {
        assertFalse(HardwareEncoder.isHardwareCodec("OMX.google.h264.encoder"))
    }

    @Test
    fun `isHardwareCodec returns false for the Codec2 AOSP software fallback`() {
        assertFalse(HardwareEncoder.isHardwareCodec("c2.android.avc.encoder"))
    }

    @Test
    fun `isHardwareCodec returns true for other OEM hardware codec name patterns`() {
        assertTrue(HardwareEncoder.isHardwareCodec("OMX.qcom.video.encoder.avc"))
        assertTrue(HardwareEncoder.isHardwareCodec("OMX.Exynos.AVC.Encoder"))
        assertTrue(HardwareEncoder.isHardwareCodec("c2.mtk.avc.encoder"))
    }

    @Test
    fun `isHardwareCodec is case-insensitive`() {
        assertFalse(HardwareEncoder.isHardwareCodec("omx.GOOGLE.h264.encoder"))
    }

    // --- safe no-ops before createInputSurface() has ever been called ---

    @Test
    fun `setBitrate is a safe no-op when codec is null`() {
        val encoder = HardwareEncoder()
        encoder.setBitrate(1_000_000) // must not throw
    }

    @Test
    fun `requestKeyFrame is a safe no-op when codec is null`() {
        val encoder = HardwareEncoder()
        encoder.requestKeyFrame() // must not throw
    }

    @Test
    fun `stop is a safe no-op when codec was never started`() {
        val encoder = HardwareEncoder()
        encoder.stop() // must not throw
    }

    @Test
    fun `codecName returns null before createInputSurface is called`() {
        val encoder = HardwareEncoder()
        assertNull(encoder.codecName())
    }

    @Test
    fun `stop is idempotent when called multiple times without starting`() {
        val encoder = HardwareEncoder()
        encoder.stop()
        encoder.stop()
    }
}
