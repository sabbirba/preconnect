package com.sabbirba.preconnect

import android.content.SharedPreferences
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Locale
import org.json.JSONArray

data class TodayWidgetItem(
    val badge: String,
    val title: String,
    val subtitle: String,
    val trailing: String,
    val trailingSub: String,
    val start: Int,
    val end: Int,
)

data class TodayWidgetDay(
    val title: String,
    val date: String,
    val items: List<TodayWidgetItem>,
)

class TodayWidgetState(
    val offset: Int,
    val title: String,
    val date: String,
    val items: List<TodayWidgetItem>,
    val highlighted: Set<TodayWidgetItem>,
    val today: TodayWidgetDay?,
) {
    companion object {
        const val MIN_DAY_OFFSET = -1
        const val MAX_DAY_OFFSET = 7
        const val SELECTED_DAY = "today_selected_day"
        const val CLEAR = "today_clear"
        const val SELECTED_AT = "today_selected_at"
        const val SELECTION_LIFETIME_MS = 10 * 60 * 1000L

        fun load(
            widgetData: SharedPreferences,
            now: Calendar,
        ): TodayWidgetState {
            val days = readDays(widgetData)
            val offset = selectedOffset(widgetData, now)
            val shownDay = dayAfter(now, offset)
            val today = days[dayKey(now)]
            val shown = days[dayKey(shownDay)]
            val items = shown?.items.orEmpty()
            val nowMinutes = now.get(Calendar.HOUR_OF_DAY) * 60 + now.get(Calendar.MINUTE)
            val weekday = SimpleDateFormat("EEEE", Locale.ENGLISH).format(shownDay.time)
            return TodayWidgetState(
                offset = offset,
                title =
                    when (offset) {
                        -1 -> "Yesterday was $weekday"
                        0 -> "Today is $weekday"
                        1 -> "Tomorrow is $weekday"
                        else -> weekday
                    },
                date = shown?.date.orEmpty(),
                items = items,
                highlighted = if (offset == 0) currentOrNext(items, nowMinutes) else emptySet(),
                today = today,
            )
        }

        fun selectedOffset(
            widgetData: SharedPreferences,
            now: Calendar,
        ): Int {
            val expiry = selectionExpiry(widgetData) ?: return 0
            if (now.timeInMillis >= expiry) return 0
            val stored = widgetData.getInt(SELECTED_DAY, 0)
            return (MIN_DAY_OFFSET..MAX_DAY_OFFSET).firstOrNull {
                dayKey(dayAfter(now, it)) == stored
            } ?: 0
        }

        fun selectionExpiry(widgetData: SharedPreferences): Long? {
            val selectedAt = runCatching { widgetData.getLong(SELECTED_AT, 0L) }.getOrDefault(0L)
            return if (selectedAt > 0L) selectedAt + SELECTION_LIFETIME_MS else null
        }

        fun dayAfter(
            now: Calendar,
            days: Int,
        ): Calendar = (now.clone() as Calendar).apply { add(Calendar.DAY_OF_MONTH, days) }

        fun dayKey(day: Calendar): Int =
            day.get(Calendar.YEAR) * 10000 +
                (day.get(Calendar.MONTH) + 1) * 100 +
                day.get(Calendar.DAY_OF_MONTH)

        private fun readDays(widgetData: SharedPreferences): Map<Int, TodayWidgetDay> {
            val days =
                runCatching { JSONArray(widgetData.getString("today_days", null) ?: "[]") }
                    .getOrNull() ?: return emptyMap()
            return (0 until days.length())
                .mapNotNull { days.optJSONObject(it) }
                .associate { day ->
                    val items = day.optJSONArray("items") ?: JSONArray()
                    day.optInt("day") to
                        TodayWidgetDay(
                            title = day.optString("title"),
                            date = day.optString("date"),
                            items =
                                (0 until items.length())
                                    .mapNotNull { items.optJSONObject(it) }
                                    .map {
                                        TodayWidgetItem(
                                            badge = it.optString("badge"),
                                            title = it.optString("title"),
                                            subtitle = it.optString("subtitle"),
                                            trailing = it.optString("trailing"),
                                            trailingSub = it.optString("trailingSub"),
                                            start = it.optInt("start", -1),
                                            end = it.optInt("end", -1),
                                        )
                                    },
                        )
                }
        }

        private fun currentOrNext(
            items: List<TodayWidgetItem>,
            nowMinutes: Int,
        ): Set<TodayWidgetItem> {
            val timed = items.filter { it.start in 0 until it.end }
            val running = timed.filter { nowMinutes in it.start until it.end }
            if (running.isNotEmpty()) return running.toSet()
            val nextStart = timed.map { it.start }.filter { it > nowMinutes }.minOrNull()
            return timed.filter { it.start == nextStart }.toSet()
        }
    }
}
