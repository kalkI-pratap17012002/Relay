package com.relay.android.feature.transfer

import android.content.Context
import dagger.hilt.android.qualifiers.ApplicationContext
import javax.inject.Inject
import javax.inject.Singleton

@Singleton
class ResumeState @Inject constructor(
    @ApplicationContext private val context: Context
) {
    private val prefs = context.getSharedPreferences("relay_resume_state", Context.MODE_PRIVATE)

    fun getLastConfirmedChunk(transferId: String): Int = prefs.getInt(keyFor(transferId), -1)

    fun setLastConfirmedChunk(transferId: String, chunkIndex: Int) {
        prefs.edit().putInt(keyFor(transferId), chunkIndex).apply()
    }

    fun clear(transferId: String) {
        prefs.edit().remove(keyFor(transferId)).apply()
    }

    private fun keyFor(transferId: String) = "resume_$transferId"
}
