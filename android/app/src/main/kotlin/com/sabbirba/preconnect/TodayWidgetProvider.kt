package com.sabbirba.preconnect

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.net.Uri
import android.os.Build
import android.widget.RemoteViews
import androidx.core.content.edit
import androidx.core.net.toUri
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetPlugin
import es.antonborri.home_widget.HomeWidgetProvider
import es.antonborri.home_widget.HomeWidgetScheduler
import java.util.Calendar

class TodayWidgetProvider : HomeWidgetProvider() {
    override fun onEnabled(context: Context) {
        super.onEnabled(context)
        TodayWidgetRefreshWorker.schedule(context)
    }

    override fun onDisabled(context: Context) {
        TodayWidgetRefreshWorker.cancel(context)
        HomeWidgetScheduler.cancel(context, javaClass.name)
        super.onDisabled(context)
    }

    override fun onReceive(
        context: Context,
        intent: Intent,
    ) {
        if (intent.action != ACTION_SHIFT_DAY) {
            super.onReceive(context, intent)
            return
        }
        val widgetData = HomeWidgetPlugin.getData(context)
        val now = Calendar.getInstance()
        val offset =
            (TodayWidgetState.selectedOffset(widgetData, now) + intent.getIntExtra(EXTRA_DELTA, 0))
                .coerceIn(TodayWidgetState.MIN_DAY_OFFSET, TodayWidgetState.MAX_DAY_OFFSET)
        widgetData.edit {
            putInt(
                TodayWidgetState.SELECTED_DAY,
                if (offset == 0) 0
                else TodayWidgetState.dayKey(TodayWidgetState.dayAfter(now, offset)),
            )
            putLong(TodayWidgetState.SELECTED_AT, if (offset == 0) 0L else now.timeInMillis)
        }
        val appWidgetManager = AppWidgetManager.getInstance(context)
        val appWidgetIds =
            appWidgetManager.getAppWidgetIds(
                ComponentName(context, TodayWidgetProvider::class.java),
            )
        onUpdate(context, appWidgetManager, appWidgetIds, widgetData)
    }

    @Suppress("DEPRECATION")
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences,
    ) {
        val now = Calendar.getInstance()
        val state = TodayWidgetState.load(widgetData, now)
        val clear = widgetData.getBoolean(TodayWidgetState.CLEAR, false)
        val openAppIntent =
            HomeWidgetLaunchIntent.getActivity(
                context,
                MainActivity::class.java,
                "preconnect://today".toUri(),
            )
        for (widgetId in appWidgetIds) {
            val views =
                RemoteViews(
                    context.packageName,
                    if (clear) R.layout.today_widget_clear else R.layout.today_widget,
                )
            views.setTextViewText(R.id.today_title, state.title)
            views.setTextViewText(R.id.today_date, state.date)
            views.setOnClickPendingIntent(R.id.today_header, openAppIntent)
            views.setOnClickPendingIntent(R.id.today_prev, shiftDayIntent(context, -1))
            views.setOnClickPendingIntent(R.id.today_next, shiftDayIntent(context, 1))
            views.setInt(
                R.id.today_prev,
                "setImageAlpha",
                if (state.offset > TodayWidgetState.MIN_DAY_OFFSET) 255 else DISABLED_ALPHA,
            )
            views.setInt(
                R.id.today_next,
                "setImageAlpha",
                if (state.offset < TodayWidgetState.MAX_DAY_OFFSET) 255 else DISABLED_ALPHA,
            )
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                val items = RemoteViews.RemoteCollectionItems.Builder().setViewTypeCount(2)
                state.items.forEachIndexed { index, item ->
                    items.addItem(
                        index.toLong(),
                        todayWidgetItemViews(context, item, item in state.highlighted, clear),
                    )
                }
                views.setRemoteAdapter(R.id.today_list, items.build())
            } else {
                val listIntent =
                    Intent(context, TodayWidgetService::class.java).apply {
                        putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, widgetId)
                        data = Uri.parse(toUri(Intent.URI_INTENT_SCHEME))
                    }
                views.setRemoteAdapter(R.id.today_list, listIntent)
            }
            val current = state.items.indexOfFirst { it in state.highlighted }
            if (current >= 0) views.setScrollPosition(R.id.today_list, current)
            views.setEmptyView(R.id.today_list, R.id.today_empty)
            views.setOnClickPendingIntent(R.id.today_empty, openAppIntent)
            views.setPendingIntentTemplate(R.id.today_list, openAppIntent)
            appWidgetManager.updateAppWidget(widgetId, views)
        }
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) {
            appWidgetManager.notifyAppWidgetViewDataChanged(appWidgetIds, R.id.today_list)
        }

        TodayWidgetRefreshWorker.schedule(context)
        val expiry = TodayWidgetState.selectionExpiry(widgetData)?.takeIf { it > now.timeInMillis }
        HomeWidgetScheduler.schedule(
            context,
            javaClass.name,
            redrawTimes(state.today?.items.orEmpty(), now) + listOfNotNull(expiry),
        )
        if (state.today == null) TodayWidgetRefreshWorker.refreshNow(context)
    }

    private fun shiftDayIntent(
        context: Context,
        delta: Int,
    ): PendingIntent =
        PendingIntent.getBroadcast(
            context,
            if (delta < 0) 1 else 2,
            Intent(context, TodayWidgetProvider::class.java)
                .setAction(ACTION_SHIFT_DAY)
                .putExtra(EXTRA_DELTA, delta),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

    private fun redrawTimes(
        items: List<TodayWidgetItem>,
        now: Calendar,
    ): List<Long> {
        val startOfDay =
            (now.clone() as Calendar).apply {
                set(Calendar.HOUR_OF_DAY, 0)
                set(Calendar.MINUTE, 0)
                set(Calendar.SECOND, 0)
                set(Calendar.MILLISECOND, 0)
            }
        val boundaries =
            items.flatMap { listOf(it.start, it.end) }.filter { it >= 0 } + MINUTES_PER_DAY
        return boundaries.map { minutes ->
            (startOfDay.clone() as Calendar).apply { add(Calendar.MINUTE, minutes) }.timeInMillis
        }
    }

    private companion object {
        const val MINUTES_PER_DAY = 24 * 60
        const val DISABLED_ALPHA = 90
        const val ACTION_SHIFT_DAY = "com.sabbirba.preconnect.TODAY_WIDGET_SHIFT_DAY"
        const val EXTRA_DELTA = "delta"
    }
}
