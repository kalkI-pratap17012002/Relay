package com.relay.android.ui

import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.ListItem
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.hilt.navigation.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.relay.android.feature.transfer.TransferProgress
import com.relay.android.feature.transfer.TransferViewModel

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun TransferScreen(viewModel: TransferViewModel = hiltViewModel()) {
    val active by viewModel.activeTransfers.collectAsStateWithLifecycle()
    val history by viewModel.history.collectAsStateWithLifecycle()

    Scaffold(topBar = { TopAppBar(title = { Text("Transfers") }) }) { padding ->
        LazyColumn(modifier = Modifier.padding(padding).fillMaxSize()) {
            item { Text("Active", style = MaterialTheme.typography.titleMedium, modifier = Modifier.padding(16.dp)) }
            items(active.values.toList(), key = { transferKey(it) }) { progress -> TransferRow(progress) }
            item { Text("History", style = MaterialTheme.typography.titleMedium, modifier = Modifier.padding(16.dp)) }
            items(history, key = { transferKey(it) }) { progress -> TransferRow(progress) }
        }
    }
}

private fun transferKey(p: TransferProgress): String = when (p) {
    is TransferProgress.InProgress -> p.transferId
    is TransferProgress.Completed -> p.transferId
    is TransferProgress.Failed -> p.transferId
    is TransferProgress.Resumed -> p.transferId
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun TransferRow(progress: TransferProgress) {
    ListItem(
        headlineContent = {
            Text(when (progress) {
                is TransferProgress.InProgress -> "Transferring... ${progress.chunksConfirmed}/${progress.totalChunks}"
                is TransferProgress.Completed -> "Completed: ${progress.fileName}"
                is TransferProgress.Failed -> "Failed: ${progress.reason}"
                is TransferProgress.Resumed -> "Resumed from chunk ${progress.fromChunk}"
            })
        },
        supportingContent = {
            if (progress is TransferProgress.InProgress) {
                val fraction = if (progress.totalBytes > 0) {
                    progress.bytesTransferred.toFloat() / progress.totalBytes.toFloat()
                } else {
                    0f
                }
                LinearProgressIndicator(progress = { fraction })
            }
        }
    )
}
