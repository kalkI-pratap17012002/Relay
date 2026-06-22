package com.relay.android.feature.transfer

import android.content.Context
import android.content.SharedPreferences
import io.mockk.every
import io.mockk.mockk
import org.junit.Assert.assertEquals
import org.junit.Test

class ResumeStateTest {

    private fun fakePrefs(): SharedPreferences {
        val store = mutableMapOf<String, Int>()
        val editor = mockk<SharedPreferences.Editor>(relaxed = true)
        every { editor.putInt(any(), any()) } answers {
            store[firstArg()] = secondArg()
            editor
        }
        every { editor.remove(any()) } answers {
            store.remove(firstArg<String>())
            editor
        }
        every { editor.apply() } answers {}

        val prefs = mockk<SharedPreferences>()
        every { prefs.getInt(any(), any()) } answers { store[firstArg()] ?: secondArg() }
        every { prefs.edit() } returns editor
        return prefs
    }

    private fun newResumeState(prefs: SharedPreferences = fakePrefs()): ResumeState {
        val context = mockk<Context> {
            every { getSharedPreferences(any(), any()) } returns prefs
        }
        return ResumeState(context)
    }

    @Test
    fun `getLastConfirmedChunk returns -1 for unknown transfer`() {
        val resumeState = newResumeState()

        assertEquals(-1, resumeState.getLastConfirmedChunk("unknown-transfer"))
    }

    @Test
    fun `setLastConfirmedChunk then getLastConfirmedChunk returns the set value`() {
        val resumeState = newResumeState()

        resumeState.setLastConfirmedChunk("transfer-1", 5)

        assertEquals(5, resumeState.getLastConfirmedChunk("transfer-1"))
    }

    @Test
    fun `clear resets the value back to -1`() {
        val resumeState = newResumeState()
        resumeState.setLastConfirmedChunk("transfer-1", 5)

        resumeState.clear("transfer-1")

        assertEquals(-1, resumeState.getLastConfirmedChunk("transfer-1"))
    }

    @Test
    fun `different transfer ids are tracked independently`() {
        val prefs = fakePrefs()
        val resumeState = newResumeState(prefs)

        resumeState.setLastConfirmedChunk("transfer-a", 3)
        resumeState.setLastConfirmedChunk("transfer-b", 7)

        assertEquals(3, resumeState.getLastConfirmedChunk("transfer-a"))
        assertEquals(7, resumeState.getLastConfirmedChunk("transfer-b"))
    }
}
