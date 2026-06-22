package com.relay.android.feature.transfer

import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import javax.inject.Inject
import javax.inject.Singleton

/**
 * In-memory store of completed/failed transfer history. No DB/DataStore exists yet in this
 * codebase for any feature, so this is intentionally in-memory only for this phase.
 */
@Singleton
class TransferHistoryStore @Inject constructor() {
    private val _history = MutableStateFlow<List<TransferProgress>>(emptyList())
    val history: StateFlow<List<TransferProgress>> = _history.asStateFlow()

    fun record(progress: TransferProgress) {
        // Only record terminal states (Completed/Failed) into history, not InProgress/Resumed
        if (progress is TransferProgress.Completed || progress is TransferProgress.Failed) {
            _history.update { it + progress }
        }
    }
}
