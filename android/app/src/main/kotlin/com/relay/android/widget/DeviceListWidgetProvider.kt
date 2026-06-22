package com.relay.android.widget

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.content.Intent
import android.widget.RemoteViews
import com.relay.android.MainActivity
import com.relay.android.R

/**
 * Home screen widget: a tap-to-launch shortcut into Relay. Built as a classic
 * [AppWidgetProvider] + [RemoteViews] (rather than Glance, which this project doesn't already
 * depend on) per Phase 9's scope.
 *
 * Scope boundary, stated plainly: a static [AppWidgetProvider] has no Hilt entry point and no
 * easy way to observe a live `StateFlow` (e.g. [com.relay.android.feature.discovery.NsdDiscovery]'s
 * `devices`) without significant additional plumbing — a bound service + broadcast pattern, or
 * migrating to Glance with its own DI story. That is a materially larger undertaking than this
 * phase's "polish" scope justifies. This widget is therefore real and functional (it genuinely
 * launches the app on tap, and updates on its declared schedule), but it does NOT show a live
 * device count in this pass. That is an explicit, documented boundary, not a silent gap.
 */
class DeviceListWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray
    ) {
        for (widgetId in appWidgetIds) {
            val views = RemoteViews(context.packageName, R.layout.widget_device_list)
            val launchIntent = Intent(context, MainActivity::class.java)
            val pendingIntent = PendingIntent.getActivity(
                context,
                0,
                launchIntent,
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
            )
            views.setOnClickPendingIntent(R.id.widget_root, pendingIntent)
            appWidgetManager.updateAppWidget(widgetId, views)
        }
    }
}
