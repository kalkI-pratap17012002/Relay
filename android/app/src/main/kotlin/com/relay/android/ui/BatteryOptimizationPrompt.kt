package com.relay.android.ui

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.PowerManager
import android.provider.Settings
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.ui.platform.LocalContext

/**
 * Prompts the user to exempt Relay from battery optimization, so background screen casting
 * isn't paused by the system once the screen turns off / Doze kicks in. Mirrors the rationale
 * dialog pattern Phase 8 used for RECORD_AUDIO (see MainActivity's showRecordAudioRationale):
 * an explanatory dialog first, with the actual system Settings intent only fired once the user
 * opts in via "Open Settings".
 */
@Composable
fun BatteryOptimizationPrompt(onDismiss: () -> Unit) {
    val context = LocalContext.current
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("Battery optimization") },
        text = {
            Text(
                "For reliable background casting, allow Relay to ignore battery optimizations. " +
                    "Without this, Android may pause casting when the screen is off."
            )
        },
        confirmButton = {
            TextButton(onClick = {
                val intent = Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS).apply {
                    data = Uri.parse("package:${context.packageName}")
                }
                context.startActivity(intent)
                onDismiss()
            }) { Text("Open Settings") }
        },
        dismissButton = { TextButton(onClick = onDismiss) { Text("Not now") } }
    )
}

fun isIgnoringBatteryOptimizations(context: Context): Boolean {
    val pm = context.getSystemService(Context.POWER_SERVICE) as PowerManager
    return pm.isIgnoringBatteryOptimizations(context.packageName)
}
