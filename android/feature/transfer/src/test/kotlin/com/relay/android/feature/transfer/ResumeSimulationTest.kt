package com.relay.android.feature.transfer

import android.content.Context
import android.content.SharedPreferences
import io.mockk.every
import io.mockk.mockk
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.security.MessageDigest
import kotlin.random.Random

/**
 * Simulates a full chunked transfer that is interrupted midway and then resumed, proving the
 * resume contract end-to-end at the logic level. There is no real two-device network in this
 * codebase yet (Phase 7/8 scope), so this is the unit-test equivalent of the spec's "test
 * harness that simulates network interruption mid-transfer."
 */
class ResumeSimulationTest {

    private fun fakePrefs(): SharedPreferences {
        val store = mutableMapOf<String, Int>()
        val editor = mockk<SharedPreferences.Editor>(relaxed = true)
        every { editor.putInt(any(), any()) } answers {
            store[firstArg()] = secondArg()
            editor
        }
        every { editor.remove(any()) } answers {
            store.remove(firstArg<String>())
            editor
        }
        every { editor.apply() } answers {}

        val prefs = mockk<SharedPreferences>()
        every { prefs.getInt(any(), any()) } answers { store[firstArg()] ?: secondArg() }
        every { prefs.edit() } returns editor
        return prefs
    }

    private fun newResumeState(): ResumeState {
        val prefs = fakePrefs()
        val context = mockk<Context> {
            every { getSharedPreferences(any(), any()) } returns prefs
        }
        return ResumeState(context)
    }

    private fun sha256(data: ByteArray): ByteArray = MessageDigest.getInstance("SHA-256").digest(data)

    @Test
    fun `transfer interrupted midway resumes from last confirmed chunk and completes correctly`() = runTest {
        val transferManager = TransferManager()
        val chunkWriter = ChunkWriter()
        val resumeState = newResumeState()

        // Source file: 7 chunks of a small chunk size for a fast, deterministic test.
        val chunkSize = 32
        val totalChunks = 7
        val sourceBytes = Random(99).nextBytes(chunkSize * totalChunks)
        val sourceFile = File.createTempFile("resume-sim-source", ".bin")
        sourceFile.deleteOnExit()
        sourceFile.writeBytes(sourceBytes)

        val expectedFullHash = sha256(sourceBytes)
        val transferId = transferManager.newTransferId()

        val destFile = File.createTempFile("resume-sim-dest", ".bin")
        destFile.deleteOnExit()

        val totalFileSize = sourceFile.length()

        // --- Phase 1: send chunks 0..3, then "interrupt" ---
        for (chunkIndex in 0..3) {
            val chunk = transferManager.readChunk(sourceFile, chunkIndex, chunkSize)
            val hash = transferManager.sha256(chunk)
            val written = chunkWriter.writeChunk(destFile, chunkIndex, chunkSize, chunk, hash, totalFileSize)
            assertTrue("chunk $chunkIndex should write successfully", written)
            resumeState.setLastConfirmedChunk(transferId, chunkIndex)
        }

        // Simulate interruption: nothing more happens here; state is what's recorded in ResumeState.

        // --- Phase 2: resume ---
        val lastConfirmed = resumeState.getLastConfirmedChunk(transferId)
        assertEquals(3, lastConfirmed)

        for (chunkIndex in (lastConfirmed + 1) until totalChunks) {
            val chunk = transferManager.readChunk(sourceFile, chunkIndex, chunkSize)
            val hash = transferManager.sha256(chunk)
            val written = chunkWriter.writeChunk(destFile, chunkIndex, chunkSize, chunk, hash, totalFileSize)
            assertTrue("chunk $chunkIndex should write successfully", written)
            resumeState.setLastConfirmedChunk(transferId, chunkIndex)
        }

        assertEquals(totalChunks - 1, resumeState.getLastConfirmedChunk(transferId))

        // --- Verify: assembled file matches the original exactly ---
        assertTrue(chunkWriter.verifyCompleteFile(destFile, expectedFullHash))
        assertEquals(sourceBytes.toList(), destFile.readBytes().toList())

        resumeState.clear(transferId)
        assertEquals(-1, resumeState.getLastConfirmedChunk(transferId))
    }
}
