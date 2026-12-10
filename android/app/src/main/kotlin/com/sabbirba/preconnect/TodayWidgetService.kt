package com.sabbirba.preconnect

import android.content.Context
import android.content.Intent
import android.view.View
import android.widget.RemoteViews
import android.widget.RemoteViewsService
import es.antonborri.home_widget.HomeWidgetPlugin
import java.util.Calendar

class TodayWidgetService : RemoteViewsService() {
    override fun onGetViewFactory(intent: Intent): RemoteViewsFactory = TodayWidgetItemsFactory(applicationContext)
}

fun todayWidgetItemViews(
    context: Context,
    item: TodayWidgetItem,
    isHighlighted: Boolean,
): RemoteViews {
    val views = RemoteViews(context.packageName, R.layout.today_widget_item)
    views.setInt(
        R.id.item_container,
        "setBackgroundResource",
        if (isHighlighted) R.drawable.card_bg_highlight else R.drawable.card_bg,
    )
    views.setTextViewText(R.id.item_badge, item.badge)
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

    override fun onCreate() {}

    override fun onDataSetChanged() {
        val state = TodayWidgetState.load(HomeWidgetPlugin.getData(context), Calendar.getInstance())
        items = state.items
        highlighted = state.highlighted
    }

    override fun onDestroy() {}

    override fun getCount(): Int = items.size

    override fun getViewAt(position: Int): RemoteViews {
        val item = items.getOrNull(position) ?: return RemoteViews(context.packageName, R.layout.today_widget_item)
        return todayWidgetItemViews(context, item, item in highlighted)
    }

    override fun getLoadingView(): RemoteViews? = null

    override fun getViewTypeCount(): Int = 1

    override fun getItemId(position: Int): Long = position.toLong()

    override fun hasStableIds(): Boolean = false
}
