package com.aidenlive.castle.ui.common

import com.aidenlive.castle.R
import java.text.DateFormat
import java.util.Date

/**
 * When a recent link was opened, the short way: "Just now", "12 min ago", "2 h ago",
 * "Yesterday", "3 days ago", then the date. [now] and [then] are Unix milliseconds.
 */
fun relativeTime(now: Long, then: Long): UiText {
    val ago = (now - then).coerceAtLeast(0)
    val minutes = ago / 60_000
    val hours = minutes / 60
    val days = hours / 24
    return when {
        minutes < 1 -> UiText.res(R.string.links_time_now)
        hours < 1 -> UiText.res(R.string.links_time_minutes, minutes.toInt())
        days < 1 -> UiText.res(R.string.links_time_hours, hours.toInt())
        days < 2 -> UiText.res(R.string.links_time_yesterday)
        days < 7 -> UiText.res(R.string.links_time_days, days.toInt())
        else -> UiText.Raw(DateFormat.getDateInstance(DateFormat.MEDIUM).format(Date(then)))
    }
}
