package com.relay.android.feature.transfer

import com.google.protobuf.kotlin.toByteString
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.withContext
import java.io.File
import java.io.RandomAccessFile
import java.security.MessageDigest
import java.util.UUID
import javax.inject.Inject
import javax.inject.Singleton

const val CHUNK_SIZE = 1024 * 1024 // 1MB

sealed interface TransferProgress {
    data class InProgress(
        val transferId: String,
        val bytesTransferred: Long,
        val totalBytes: Long,
        val chunksConfirmed: Int,
        val totalChunks: Int
    ) : TransferProgress

    data class Completed(val transferId: String, val fileName: String) : TransferProgress
    data class Failed(val transferId: String, val reason: String) : TransferProgress
    data class Resumed(val transferId: String, val fromChunk: Int) : TransferProgress
}

@Singleton
class TransferManager @Inject constructor() {
    private val _activeTransfers = MutableStateFlow<Map<String, TransferProgress>>(emptyMap())
    val activeTransfers: StateFlow<Map<String, TransferProgress>> = _activeTransfers

    /**
     * Updates the active-transfers map for [transferId]. Terminal states (Completed/Failed)
     * remove the entry rather than leaving a stale terminal status in the active set; all other
     * states (InProgress/Resumed) upsert the latest progress. Uses [MutableStateFlow.update] for
     * atomic CAS-based updates so concurrent callers can't drop each other's writes.
     */
    fun updateProgress(transferId: String, progress: TransferProgress) {
        _activeTransfers.update { current ->
            if (progress is TransferProgress.Completed || progress is TransferProgress.Failed) {
                current - transferId
            } else {
                current + (transferId to progress)
            }
        }
    }

    /**
     * Builds a manifest by chunking the file and computing per-chunk + overall SHA-256.
     * Returns the manifest plus the list of per-chunk SHA-256 hashes (index-aligned with chunks).
     */
    suspend fun buildManifest(file: File, transferId: String = newTransferId()): Pair<relay.Relay.TransferManifest, List<ByteArray>> =
        withContext(Dispatchers.IO) {
            val fileSize = file.length()
            val totalChunks = if (fileSize == 0L) 0 else ((fileSize + CHUNK_SIZE - 1) / CHUNK_SIZE).toInt()

            val overallDigest = MessageDigest.getInstance("SHA-256")
            val chunkHashes = mutableListOf<ByteArray>()

            RandomAccessFile(file, "r").use { raf ->
                for (index in 0 until totalChunks) {
                    val remaining = fileSize - index.toLong() * CHUNK_SIZE
                    val size = minOf(CHUNK_SIZE.toLong(), remaining).toInt()
                    val buffer = ByteArray(size)
                    raf.seek(index.toLong() * CHUNK_SIZE)
                    raf.readFully(buffer)
                    overallDigest.update(buffer)
                    chunkHashes.add(sha256(buffer))
                }
            }

            val manifest = relay.transferManifest {
                this.transferId = transferId
                this.fileName = file.name
                this.fileSize = fileSize
                this.fileHashSha256 = overallDigest.digest().toByteString()
                this.chunkSize = CHUNK_SIZE
                this.totalChunks = totalChunks
            }

            manifest to chunkHashes
        }

    /** Computes SHA-256 of a byte array. */
    fun sha256(data: ByteArray): ByteArray =
        MessageDigest.getInstance("SHA-256").digest(data)

    /** Reads a specific chunk index from a file (for resumable sending). */
    suspend fun readChunk(file: File, chunkIndex: Int, chunkSize: Int = CHUNK_SIZE): ByteArray =
        withContext(Dispatchers.IO) {
            val fileSize = file.length()
            val offset = chunkIndex.toLong() * chunkSize
            val remaining = fileSize - offset
            require(remaining > 0) { "Chunk index $chunkIndex is out of range for file of size $fileSize" }
            val size = minOf(chunkSize.toLong(), remaining).toInt()
            val buffer = ByteArray(size)
            RandomAccessFile(file, "r").use { raf ->
                raf.seek(offset)
                raf.readFully(buffer)
            }
            buffer
        }

    fun newTransferId(): String = UUID.randomUUID().toString()
}
