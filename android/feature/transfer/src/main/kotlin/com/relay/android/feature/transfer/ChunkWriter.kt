package com.relay.android.feature.transfer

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
    fun writeChunk(tempFile: File, chunkIndex: Int, chunkSize: Int, data: ByteArray, expectedHash: ByteArray): Boolean {
        val actualHash = MessageDigest.getInstance("SHA-256").digest(data)
        if (!actualHash.contentEquals(expectedHash)) return false
        RandomAccessFile(tempFile, "rw").use { raf ->
            raf.seek(chunkIndex.toLong() * chunkSize)
            raf.write(data)
        }
        return true
    }

    /** Verifies the fully assembled file matches the expected overall SHA-256. */
    fun verifyCompleteFile(file: File, expectedHash: ByteArray): Boolean {
        val digest = MessageDigest.getInstance("SHA-256")
        file.inputStream().use { input ->
            val buffer = ByteArray(8192)
            var read: Int
            while (input.read(buffer).also { read = it } != -1) {
                digest.update(buffer, 0, read)
            }
        }
        return digest.digest().contentEquals(expectedHash)
    }
}
