package com.relay.android.feature.transfer

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.File
import java.io.RandomAccessFile
import java.security.MessageDigest
import javax.inject.Inject

class ChunkWriter @Inject constructor() {
    /**
     * Writes a chunk to the correct offset in a temp file (RandomAccessFile.seek + write),
     * after verifying the chunk's SHA-256 matches chunk_hash_sha256.
     * Returns true if the chunk was written successfully (hash matched), false if hash mismatch
     * (caller should NOT advance the confirmed-chunk counter on false).
     */
    suspend fun writeChunk(
        tempFile: File,
        chunkIndex: Int,
        chunkSize: Int,
        data: ByteArray,
        expectedHash: ByteArray,
        totalFileSize: Long
    ): Boolean =
        withContext(Dispatchers.IO) {
            val actualHash = MessageDigest.getInstance("SHA-256").digest(data)
            if (!actualHash.contentEquals(expectedHash)) return@withContext false
            RandomAccessFile(tempFile, "rw").use { raf ->
                if (raf.length() < totalFileSize) {
                    raf.setLength(totalFileSize)
                }
                raf.seek(chunkIndex.toLong() * chunkSize)
                raf.write(data)
            }
            true
        }

    /** Verifies the fully assembled file matches the expected overall SHA-256. */
    suspend fun verifyCompleteFile(file: File, expectedHash: ByteArray): Boolean =
        withContext(Dispatchers.IO) {
            val digest = MessageDigest.getInstance("SHA-256")
            file.inputStream().use { input ->
                val buffer = ByteArray(8192)
                var read: Int
                while (input.read(buffer).also { read = it } != -1) {
                    digest.update(buffer, 0, read)
                }
            }
            digest.digest().contentEquals(expectedHash)
        }
}
