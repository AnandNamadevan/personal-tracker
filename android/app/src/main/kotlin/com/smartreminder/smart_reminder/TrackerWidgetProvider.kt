package com.smartreminder.smart_reminder

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetProvider

/// Home-screen "today's tracker entries" glance. Text is pushed from Flutter
/// via home_widget (TrackerWidgetService); tapping it opens the app.
class TrackerWidgetProvider : HomeWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences
    ) {
        appWidgetIds.forEach { widgetId ->
            val views = RemoteViews(context.packageName, R.layout.tracker_widget).apply {
                setTextViewText(
                    R.id.widget_title,
                    widgetData.getString("tracker_title", "Tracker")
                )
                setTextViewText(
                    R.id.widget_body,
                    widgetData.getString("tracker_body", "Tap to open")
                )
                setOnClickPendingIntent(
                    R.id.widget_root,
                    HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java)
                )
            }
            appWidgetManager.updateAppWidget(widgetId, views)
        }
    }
}
