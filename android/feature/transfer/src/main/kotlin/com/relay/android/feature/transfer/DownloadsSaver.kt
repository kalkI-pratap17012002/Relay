package com.relay.android.feature.transfer

import android.content.ContentValues
import android.content.Context
import android.net.Uri
import android.os.Environment
import android.provider.MediaStore
import dagger.hilt.android.qualifiers.ApplicationContext
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.File
import javax.inject.Inject

/**
 * Saves completed, verified transfer files into the public Downloads collection via MediaStore.
 * minSdk = 29 (Android 10 / Q), so the MediaStore.Downloads collection is always available —
 * no legacy pre-Q fallback path is needed.
 */
class DownloadsSaver @Inject constructor(
    @ApplicationContext private val context: Context
) {
    /** Copies a completed, verified transfer file into the public Downloads collection. */
    suspend fun saveToDownloads(sourceFile: File, displayName: String, mimeType: String = "application/octet-stream"): Uri? =
        withContext(Dispatchers.IO) {
            val values = ContentValues().apply {
                put(MediaStore.MediaColumns.DISPLAY_NAME, displayName)
                put(MediaStore.MediaColumns.MIME_TYPE, mimeType)
                put(MediaStore.MediaColumns.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS)
            }
            val resolver = context.contentResolver
            val uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values) ?: return@withContext null
            resolver.openOutputStream(uri)?.use { out ->
                sourceFile.inputStream().use { it.copyTo(out) }
            }
            uri
        }
}
