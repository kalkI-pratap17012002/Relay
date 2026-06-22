package com.relay.android

import android.app.Application
import com.relay.android.notifications.RelayNotificationChannels
import dagger.hilt.android.HiltAndroidApp

@HiltAndroidApp
class RelayApplication : Application() {
    override fun onCreate() {
        super.onCreate()
        RelayNotificationChannels.registerAll(this)
    }
}
