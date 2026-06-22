package com.relay.android.feature.transfer

import android.content.ContentResolver
import android.content.ContentValues
import android.content.Context
import android.net.Uri
import android.provider.MediaStore
import io.mockk.every
import io.mockk.mockk
import io.mockk.mockkConstructor
import io.mockk.unmockkAll
import io.mockk.verify
import kotlinx.coroutines.test.runTest
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test
import java.io.ByteArrayOutputStream
import java.io.File

class DownloadsSaverTest {

    @After
    fun tearDown() {
        unmockkAll()
    }

    @Test
    fun `saveToDownloads calls contentResolver insert with correct display name and mime type`() = runTest {
        // android.content.ContentValues.put() is a stub that throws "not mocked" under plain JUnit
        // (no Robolectric in this module), so stub the constructed instance's methods directly.
        mockkConstructor(ContentValues::class)
        every { anyConstructed<ContentValues>().put(any<String>(), any<String>()) } returns Unit

        val sourceFile = File.createTempFile("downloads-saver-test", ".bin")
        sourceFile.deleteOnExit()
        sourceFile.writeBytes(byteArrayOf(1, 2, 3))

        val resultUri = mockk<Uri>()
        val resolver = mockk<ContentResolver>()
        every { resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, any()) } returns resultUri
        every { resolver.openOutputStream(resultUri) } returns ByteArrayOutputStream()

        val context = mockk<Context> {
            every { contentResolver } returns resolver
        }

        val saver = DownloadsSaver(context)
        val uri = saver.saveToDownloads(sourceFile, "myfile.bin", "application/zip")

        assertEquals(resultUri, uri)
        verify { resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, any()) }
        verify { anyConstructed<ContentValues>().put(MediaStore.MediaColumns.DISPLAY_NAME, "myfile.bin") }
        verify { anyConstructed<ContentValues>().put(MediaStore.MediaColumns.MIME_TYPE, "application/zip") }
    }

    @Test
    fun `saveToDownloads returns null when insert fails`() = runTest {
        mockkConstructor(ContentValues::class)
        every { anyConstructed<ContentValues>().put(any<String>(), any<String>()) } returns Unit

        val sourceFile = File.createTempFile("downloads-saver-test", ".bin")
        sourceFile.deleteOnExit()

        val resolver = mockk<ContentResolver>()
        every { resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, any()) } returns null

        val context = mockk<Context> {
            every { contentResolver } returns resolver
        }

        val saver = DownloadsSaver(context)
        val uri = saver.saveToDownloads(sourceFile, "myfile.bin")

        assertNull(uri)
    }
}
