package com.smartreminder.smart_reminder

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetProvider
import java.util.Calendar

/// Home-screen "quote of the day" glance, topped with a "days left in year"
/// card. The quote text is pushed from Flutter (MotivationWidgetService) —
/// but the countdown is computed right here, natively, from the device's own
/// clock every time onUpdate fires (Android's own periodic widget refresh,
/// independent of whether the app is ever opened that day). A value baked in
/// by Flutter would otherwise stay stuck at yesterday's count until the app
/// next ran.
class MotivationWidgetProvider : HomeWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences
    ) {
        val now = Calendar.getInstance()
        val year = now.get(Calendar.YEAR)
        val dayOfYear = now.get(Calendar.DAY_OF_YEAR)
        val isLeap = (year % 4 == 0 && year % 100 != 0) || year % 400 == 0
        val totalDays = if (isLeap) 366 else 365
        val daysLeft = totalDays - dayOfYear + 1
        val progress = ((dayOfYear.toDouble() / totalDays) * 1000)
            .toInt()
            .coerceIn(0, 1000)
        val title =
            if (daysLeft <= 1) "Last day of $year!" else "$daysLeft days left in $year"

        appWidgetIds.forEach { widgetId ->
            val views = RemoteViews(context.packageName, R.layout.motivation_widget).apply {
                setTextViewText(R.id.widget_countdown_title, title)
                setProgressBar(R.id.widget_countdown_progress, 1000, progress, false)
                setTextViewText(
                    R.id.widget_body,
                    widgetData.getString("motivation_body", "Tap to open")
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
