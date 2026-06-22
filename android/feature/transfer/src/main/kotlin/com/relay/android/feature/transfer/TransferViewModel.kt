package com.relay.android.feature.transfer

import androidx.lifecycle.ViewModel
import dagger.hilt.android.lifecycle.HiltViewModel
import kotlinx.coroutines.flow.StateFlow
import javax.inject.Inject

@HiltViewModel
class TransferViewModel @Inject constructor(
    private val transferManager: TransferManager,
    private val historyStore: TransferHistoryStore
) : ViewModel() {
    val activeTransfers: StateFlow<Map<String, TransferProgress>> = transferManager.activeTransfers
    val history: StateFlow<List<TransferProgress>> = historyStore.history
}
