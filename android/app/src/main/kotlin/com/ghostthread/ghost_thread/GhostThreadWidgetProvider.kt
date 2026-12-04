package com.ghostthread.ghost_thread

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.net.Uri
import android.os.Bundle
import android.view.View
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetBackgroundIntent
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetPlugin
import org.json.JSONArray

class GhostThreadWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, widgetIds: IntArray) {
        widgetIds.forEach { id -> render(context, manager, id, manager.getAppWidgetOptions(id)) }
    }

    override fun onAppWidgetOptionsChanged(
        context: Context, manager: AppWidgetManager, id: Int, options: Bundle,
    ) {
        render(context, manager, id, options)
    }

    private fun render(context: Context, manager: AppWidgetManager, id: Int, options: Bundle) {
        val width = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH)
        val height = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT)
        val medium = width >= 160 && height >= 100
        val large = medium && height >= 175
        val views = RemoteViews(context.packageName, R.layout.ghost_thread_widget)
        val stored = HomeWidgetPlugin.getData(context).getString("ghost_thread_cards", null)
        val cards = runCatching { JSONArray(stored ?: "[]") }.getOrElse { JSONArray() }
        val first = cards.optJSONObject(0)
        val rowIds = intArrayOf(R.id.widget_thought, R.id.widget_second, R.id.widget_third)
        rowIds.forEachIndexed { index, viewId ->
            val card = cards.optJSONObject(index)
            val visible = if (index == 0) medium else large && card != null
            views.setViewVisibility(viewId, if (visible) View.VISIBLE else View.GONE)
            views.setTextViewText(viewId, card?.optString("text") ?: "No unfinished thoughts")
            card?.optString("id")?.takeIf(::validId)?.let { thread ->
                views.setOnClickPendingIntent(viewId, launch(context, "ghostthread://action/continue/$thread"))
            }
        }
        val thread = first?.optString("id")?.takeIf(::validId)
        views.setViewVisibility(R.id.widget_actions, if (medium && thread != null) View.VISIBLE else View.GONE)
        views.setOnClickPendingIntent(R.id.widget_capture, launch(context, "ghostthread://capture"))
        views.setOnClickPendingIntent(R.id.widget_mic, launch(context, "ghostthread://capture/voice"))
        if (thread != null) {
            views.setOnClickPendingIntent(R.id.widget_continue, launch(context, "ghostthread://action/continue/$thread"))
            views.setOnClickPendingIntent(R.id.widget_kill,
                HomeWidgetBackgroundIntent.getBroadcast(context, Uri.parse("ghostthread://action/kill/$thread")))
        }
        manager.updateAppWidget(id, views)
    }

    private fun launch(context: Context, uri: String) =
        HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java, Uri.parse(uri))

    private fun validId(id: String) = Regex("^[A-Za-z0-9_-]{1,128}$").matches(id)
}
