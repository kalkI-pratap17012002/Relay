package com.relay.android.feature.transfer

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class TransferHistoryStoreTest {

    @Test
    fun `record Completed adds to history`() {
        val store = TransferHistoryStore()
        val completed = TransferProgress.Completed(transferId = "t1", fileName = "file.bin")

        store.record(completed)

        assertEquals(listOf(completed), store.history.value)
    }

    @Test
    fun `record Failed adds to history`() {
        val store = TransferHistoryStore()
        val failed = TransferProgress.Failed(transferId = "t1", reason = "network error")

        store.record(failed)

        assertEquals(listOf(failed), store.history.value)
    }

    @Test
    fun `record InProgress does not add to history`() {
        val store = TransferHistoryStore()
        val inProgress = TransferProgress.InProgress(
            transferId = "t1",
            bytesTransferred = 10L,
            totalBytes = 100L,
            chunksConfirmed = 1,
            totalChunks = 10
        )

        store.record(inProgress)

        assertTrue(store.history.value.isEmpty())
    }

    @Test
    fun `record Resumed does not add to history`() {
        val store = TransferHistoryStore()
        val resumed = TransferProgress.Resumed(transferId = "t1", fromChunk = 3)

        store.record(resumed)

        assertTrue(store.history.value.isEmpty())
    }

    @Test
    fun `multiple records accumulate in order`() {
        val store = TransferHistoryStore()
        val completed1 = TransferProgress.Completed(transferId = "t1", fileName = "a.bin")
        val failed = TransferProgress.Failed(transferId = "t2", reason = "timeout")
        val completed2 = TransferProgress.Completed(transferId = "t3", fileName = "b.bin")

        store.record(completed1)
        store.record(failed)
        store.record(completed2)

        assertEquals(listOf(completed1, failed, completed2), store.history.value)
    }

    @Test
    fun `record is thread-safe under concurrent calls`() = runTest {
        val store = TransferHistoryStore()
        val jobs = (1..100).map { i ->
            launch(Dispatchers.Default) {
                store.record(TransferProgress.Completed("transfer-$i", "file-$i.txt"))
            }
        }
        jobs.forEach { it.join() }
        assertEquals(100, store.history.value.size)
    }
}
