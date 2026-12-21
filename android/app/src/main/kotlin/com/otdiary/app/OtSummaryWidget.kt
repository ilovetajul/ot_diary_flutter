package com.otdiary.app

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.widget.RemoteViews
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/**
 * Lightweight launcher widget. It reads only the current account's already
 * aggregated monthly summary written by Flutter; it never accesses Firebase.
 */
class OtSummaryWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        ids.forEach { renderSafely(context, manager, it) }
    }

    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        // Re-render already placed widgets after an app update so launchers
        // do not keep a stale RemoteViews layout from the previous version.
        if (intent.action == Intent.ACTION_MY_PACKAGE_REPLACED) {
            refresh(context)
        }
    }

    companion object {
        private const val PREFS = "ot_diary_widget"

        fun store(context: Context, month: String, hours: String, days: String) {
            context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
                .putString("month", month)
                .putString("hours", hours)
                .putString("days", days)
                .apply()
            refresh(context)
        }

        fun clear(context: Context) {
            context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().clear().apply()
            refresh(context)
        }

        private fun refresh(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(ComponentName(context, OtSummaryWidget::class.java))
            ids.forEach { renderSafely(context, manager, it) }
        }

        private fun renderSafely(context: Context, manager: AppWidgetManager, id: Int) {
            try {
                render(context, manager, id)
            } catch (_: RuntimeException) {
                // A launcher must never be left with a broken RemoteViews tree.
                val fallback = RemoteViews(context.packageName, R.layout.ot_summary_widget)
                fallback.setTextViewText(R.id.widget_month, "এই মাসের OT")
                fallback.setTextViewText(R.id.widget_hours, "--")
                fallback.setTextViewText(R.id.widget_days, "অ্যাপ খুলে আবার চেষ্টা করুন")
                attachLaunchAction(context, fallback)
                manager.updateAppWidget(id, fallback)
            }
        }

        private fun render(context: Context, manager: AppWidgetManager, id: Int) {
            val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            val month = SimpleDateFormat("yyyy-MM", Locale.US).format(Date())
            val fresh = prefs.getString("month", "") == month
            val hours = if (fresh) prefs.getString("hours", "0") ?: "0" else "0"
            val days = if (fresh) prefs.getString("days", "0") ?: "0" else "0"

            val views = RemoteViews(context.packageName, R.layout.ot_summary_widget)
            views.setTextViewText(R.id.widget_month, if (fresh) month else "এই মাসের OT")
            views.setTextViewText(R.id.widget_hours, if (fresh) "$hours ঘণ্টা" else "-- ঘণ্টা")
            views.setTextViewText(
                R.id.widget_days,
                if (fresh) "$days দিন OT হয়েছে" else "তথ্য আপডেট করতে OT Diary খুলুন"
            )
            attachLaunchAction(context, views)
            manager.updateAppWidget(id, views)
        }

        private fun attachLaunchAction(context: Context, views: RemoteViews) {
            val intent = Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
            }
            val pending = PendingIntent.getActivity(
                context,
                0,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            views.setOnClickPendingIntent(R.id.widget_root, pending)
        }
    }
}
