package com.relay.android.feature.transfer

import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.security.MessageDigest
import kotlin.random.Random

class TransferManagerTest {

    private fun tempFileWithContent(sizeBytes: Int, seed: Long = 42L): File {
        val file = File.createTempFile("transfer-manager-test", ".bin")
        file.deleteOnExit()
        val random = Random(seed)
        file.outputStream().use { out ->
            val buffer = ByteArray(sizeBytes)
            random.nextBytes(buffer)
            out.write(buffer)
        }
        return file
    }

    @Test
    fun `sha256 produces correct hash for known test vector abc`() {
        val manager = TransferManager()
        val hash = manager.sha256("abc".toByteArray())
        val hex = hash.joinToString("") { "%02x".format(it) }
        assertEquals("ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad", hex)
    }

    @Test
    fun `sha256 produces correct hash for empty input`() {
        val manager = TransferManager()
        val hash = manager.sha256(ByteArray(0))
        val hex = hash.joinToString("") { "%02x".format(it) }
        assertEquals("e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855", hex)
    }

    @Test
    fun `buildManifest produces correct total_chunks, file_size, and file_hash`() = runTest {
        val manager = TransferManager()
        val sizeBytes = (2.5 * CHUNK_SIZE).toInt()
        val file = tempFileWithContent(sizeBytes)

        val (manifest, chunkHashes) = manager.buildManifest(file)

        val expectedChunks = ((sizeBytes + CHUNK_SIZE - 1) / CHUNK_SIZE)
        assertEquals(expectedChunks, manifest.totalChunks)
        assertEquals(sizeBytes.toLong(), manifest.fileSize)
        assertEquals(expectedChunks, chunkHashes.size)

        val expectedDigest = MessageDigest.getInstance("SHA-256").digest(file.readBytes())
        assertArrayEquals(expectedDigest, manifest.fileHashSha256.toByteArray())

        assertEquals(CHUNK_SIZE, manifest.chunkSize)
        assertTrue(manifest.transferId.isNotBlank())
        assertEquals(file.name, manifest.fileName)
    }

    @Test
    fun `buildManifest handles file smaller than one chunk`() = runTest {
        val manager = TransferManager()
        val file = tempFileWithContent(1234)

        val (manifest, chunkHashes) = manager.buildManifest(file)

        assertEquals(1, manifest.totalChunks)
        assertEquals(1234L, manifest.fileSize)
        assertEquals(1, chunkHashes.size)
    }

    @Test
    fun `readChunk returns correct bytes for first chunk`() = runTest {
        val manager = TransferManager()
        val sizeBytes = (2.5 * CHUNK_SIZE).toInt()
        val file = tempFileWithContent(sizeBytes)
        val fullBytes = file.readBytes()

        val chunk0 = manager.readChunk(file, 0)

        assertEquals(CHUNK_SIZE, chunk0.size)
        assertArrayEquals(fullBytes.copyOfRange(0, CHUNK_SIZE), chunk0)
    }

    @Test
    fun `readChunk returns correct bytes for middle chunk`() = runTest {
        val manager = TransferManager()
        val sizeBytes = (2.5 * CHUNK_SIZE).toInt()
        val file = tempFileWithContent(sizeBytes)
        val fullBytes = file.readBytes()

        val chunk1 = manager.readChunk(file, 1)

        assertEquals(CHUNK_SIZE, chunk1.size)
        assertArrayEquals(fullBytes.copyOfRange(CHUNK_SIZE, 2 * CHUNK_SIZE), chunk1)
    }

    @Test
    fun `readChunk returns correct shorter bytes for final chunk`() = runTest {
        val manager = TransferManager()
        val sizeBytes = (2.5 * CHUNK_SIZE).toInt()
        val file = tempFileWithContent(sizeBytes)
        val fullBytes = file.readBytes()

        val finalChunkIndex = 2
        val chunkFinal = manager.readChunk(file, finalChunkIndex)

        val expectedSize = sizeBytes - finalChunkIndex * CHUNK_SIZE
        assertEquals(expectedSize, chunkFinal.size)
        assertArrayEquals(fullBytes.copyOfRange(finalChunkIndex * CHUNK_SIZE, sizeBytes), chunkFinal)
    }

    @Test
    fun `newTransferId generates unique non-blank ids`() {
        val manager = TransferManager()
        val id1 = manager.newTransferId()
        val id2 = manager.newTransferId()

        assertTrue(id1.isNotBlank())
        assertTrue(id2.isNotBlank())
        assertTrue(id1 != id2)
    }

    @Test
    fun `updateProgress adds InProgress entry then Completed update clears it`() {
        val manager = TransferManager()
        val transferId = "t1"
        val inProgress = TransferProgress.InProgress(
            transferId = transferId,
            bytesTransferred = 10L,
            totalBytes = 100L,
            chunksConfirmed = 1,
            totalChunks = 10
        )

        manager.updateProgress(transferId, inProgress)
        assertEquals(mapOf(transferId to inProgress), manager.activeTransfers.value)

        manager.updateProgress(transferId, TransferProgress.Completed(transferId, "file.bin"))
        assertTrue(manager.activeTransfers.value.isEmpty())
    }
}
