package io.github.uekala.ladecockpit

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.widget.RemoteViews

/** Homescreen-Widget: zeigt, was die App zuletzt vom Server geladen hat. Ein Tipp öffnet die App. */
class LadecockpitWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        for (id in ids) manager.updateAppWidget(id, views(context))
    }

    companion object {
        const val PREFS = "ladecockpit_widget"

        fun refresh(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(ComponentName(context, LadecockpitWidget::class.java))
            for (id in ids) manager.updateAppWidget(id, views(context))
        }

        private fun views(context: Context): RemoteViews {
            val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            val views = RemoteViews(context.packageName, R.layout.ladecockpit_widget)
            views.setTextViewText(R.id.widget_soc, prefs.getString("soc", "–"))
            views.setTextViewText(R.id.widget_status, prefs.getString("status", "Ladecockpit"))
            views.setTextViewText(R.id.widget_month, prefs.getString("month", ""))
            views.setTextViewText(R.id.widget_next, prefs.getString("next", ""))
            views.setTextViewText(R.id.widget_updated,
                prefs.getString("updated", context.getString(R.string.ladecockpit_widget_open)))
            val intent = Intent(context, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
            val pending = PendingIntent.getActivity(context, 0, intent,
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
            views.setOnClickPendingIntent(R.id.widget_root, pending)
            return views
        }
    }
}
