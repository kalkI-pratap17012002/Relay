package com.relay.android.feature.transfer

import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.io.RandomAccessFile
import java.security.MessageDigest
import kotlin.random.Random

class ChunkWriterTest {

    private fun newTempFile(): File {
        val file = File.createTempFile("chunk-writer-test", ".bin")
        file.deleteOnExit()
        return file
    }

    private fun sha256(data: ByteArray): ByteArray = MessageDigest.getInstance("SHA-256").digest(data)

    @Test
    fun `writeChunk with correct hash writes data at the right offset`() = runTest {
        val writer = ChunkWriter()
        val tempFile = newTempFile()
        val chunkSize = 16
        val data = Random(1).nextBytes(chunkSize)
        val hash = sha256(data)

        val totalFileSize = 3L * chunkSize
        val result = writer.writeChunk(
            tempFile,
            chunkIndex = 2,
            chunkSize = chunkSize,
            data = data,
            expectedHash = hash,
            totalFileSize = totalFileSize
        )

        assertTrue(result)
        RandomAccessFile(tempFile, "r").use { raf ->
            raf.seek(2L * chunkSize)
            val readBack = ByteArray(chunkSize)
            raf.readFully(readBack)
            assertArrayEquals(data, readBack)
        }
    }

    @Test
    fun `writeChunk with wrong hash returns false and does not write data`() = runTest {
        val writer = ChunkWriter()
        val tempFile = newTempFile()
        val chunkSize = 16
        val data = Random(2).nextBytes(chunkSize)
        val wrongHash = sha256("totally different".toByteArray())

        val result = writer.writeChunk(
            tempFile,
            chunkIndex = 0,
            chunkSize = chunkSize,
            data = data,
            expectedHash = wrongHash,
            totalFileSize = chunkSize.toLong()
        )

        assertFalse(result)
        // File should remain untouched (still zero-length) since the hash check happens before seek+write.
        assertEquals(0L, tempFile.length())
    }

    @Test
    fun `verifyCompleteFile returns true for matching hash and false for mismatched hash`() = runTest {
        val writer = ChunkWriter()
        val tempFile = newTempFile()
        val content = Random(3).nextBytes(1024)
        tempFile.writeBytes(content)
        val correctHash = sha256(content)
        val wrongHash = sha256("not the content".toByteArray())

        assertTrue(writer.verifyCompleteFile(tempFile, correctHash))
        assertFalse(writer.verifyCompleteFile(tempFile, wrongHash))
    }

    @Test
    fun `writing chunks out of order assembles correct final file`() = runTest {
        val writer = ChunkWriter()
        val tempFile = newTempFile()
        val chunkSize = 16

        val chunk0 = Random(10).nextBytes(chunkSize)
        val chunk1 = Random(11).nextBytes(chunkSize)
        val chunk2 = Random(12).nextBytes(chunkSize)

        val totalFileSize = 3L * chunkSize

        // Write out of order: chunk 2, then chunk 0, then chunk 1.
        assertTrue(writer.writeChunk(tempFile, 2, chunkSize, chunk2, sha256(chunk2), totalFileSize))
        assertTrue(writer.writeChunk(tempFile, 0, chunkSize, chunk0, sha256(chunk0), totalFileSize))
        assertTrue(writer.writeChunk(tempFile, 1, chunkSize, chunk1, sha256(chunk1), totalFileSize))

        val expected = chunk0 + chunk1 + chunk2
        val actual = tempFile.readBytes()
        assertArrayEquals(expected, actual)

        val expectedFullHash = sha256(expected)
        assertTrue(writer.verifyCompleteFile(tempFile, expectedFullHash))
    }
}
