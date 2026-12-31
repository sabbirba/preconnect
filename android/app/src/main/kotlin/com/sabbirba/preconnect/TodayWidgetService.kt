package com.sabbirba.preconnect

import android.content.Context
import android.content.Intent
import android.view.View
import android.widget.RemoteViews
import android.widget.RemoteViewsService
import es.antonborri.home_widget.HomeWidgetPlugin
import java.util.Calendar

class TodayWidgetService : RemoteViewsService() {
    override fun onGetViewFactory(intent: Intent): RemoteViewsFactory =
        TodayWidgetItemsFactory(applicationContext)
}

fun todayWidgetItemViews(
    context: Context,
    item: TodayWidgetItem,
    isHighlighted: Boolean,
    clear: Boolean,
): RemoteViews {
    val views =
        RemoteViews(
            context.packageName,
            if (clear) R.layout.today_widget_item_clear else R.layout.today_widget_item,
        )
    views.setTextViewText(R.id.item_badge, item.badge)
    views.setTextViewText(R.id.item_badge_highlight, item.badge)
    views.setViewVisibility(R.id.item_badge, if (isHighlighted) View.GONE else View.VISIBLE)
    views.setViewVisibility(
        R.id.item_badge_highlight,
        if (isHighlighted) View.VISIBLE else View.GONE,
    )
    views.setTextViewText(R.id.item_title, item.title)
    views.setTextViewText(R.id.item_subtitle, item.subtitle)
    views.setViewVisibility(
        R.id.item_trailing_container,
        if (item.trailing.isEmpty()) View.GONE else View.VISIBLE,
    )
    views.setTextViewText(R.id.item_trailing, item.trailing)
    views.setTextViewText(R.id.item_trailing_sub, item.trailingSub)
    views.setOnClickFillInIntent(R.id.item_container, Intent())
    return views
}

private class TodayWidgetItemsFactory(
    private val context: Context,
) : RemoteViewsService.RemoteViewsFactory {
    private var items: List<TodayWidgetItem> = emptyList()
    private var highlighted: Set<TodayWidgetItem> = emptySet()
    private var clear = false

    override fun onCreate() {}

    override fun onDataSetChanged() {
        val widgetData = HomeWidgetPlugin.getData(context)
        val state = TodayWidgetState.load(widgetData, Calendar.getInstance())
        clear = widgetData.getBoolean(TodayWidgetState.CLEAR, false)
        items = state.items
        highlighted = state.highlighted
    }

    override fun onDestroy() {}

    override fun getCount(): Int = items.size

    override fun getViewAt(position: Int): RemoteViews {
        val item =
            items.getOrNull(position)
                ?: return RemoteViews(context.packageName, R.layout.today_widget_item)
        return todayWidgetItemViews(context, item, item in highlighted, clear)
    }

    override fun getLoadingView(): RemoteViews? = null

    override fun getViewTypeCount(): Int = 2

    override fun getItemId(position: Int): Long = position.toLong()

    override fun hasStableIds(): Boolean = false
}
