package cn.jingji.jingji

import android.content.ContentProviderOperation
import android.content.ContentUris
import android.content.Context
import android.provider.CalendarContract
import android.provider.CalendarContract.Calendars
import android.provider.CalendarContract.Events
import android.provider.CalendarContract.Reminders
import java.util.TimeZone
import java.util.UUID

class PeriodCalendar(context: Context) {
    private val resolver = context.contentResolver
    private val prefs = context.getSharedPreferences("period_calendar", Context.MODE_PRIVATE)

    fun calendars(): List<Map<String, String>> {
        val rows = mutableListOf<Map<String, String>>()
        val columns = arrayOf(Calendars._ID, Calendars.CALENDAR_DISPLAY_NAME,
            Calendars.ACCOUNT_NAME, Calendars.ACCOUNT_TYPE, Calendars.ALLOWED_REMINDERS,
            Calendars.MAX_REMINDERS)
        val filter = "${Calendars.VISIBLE}=1 AND ${Calendars.CALENDAR_ACCESS_LEVEL}>=?"
        checkNotNull(resolver.query(Calendars.CONTENT_URI, columns, filter,
            arrayOf(Calendars.CAL_ACCESS_CONTRIBUTOR.toString()), null)).use { c ->
            while (c.moveToNext()) {
                val allowed = c.getString(4)
                if (!allowed.isNullOrBlank() && Reminders.METHOD_ALERT.toString() !in allowed.split(",")) continue
                if (!c.isNull(5) && c.getInt(5) == 0) continue
                val account = c.getString(2).orEmpty()
                val type = c.getString(3).orEmpty()
                val label = if (type == CalendarContract.ACCOUNT_TYPE_LOCAL) "本机" else account
                rows.add(mapOf("id" to c.getLong(0).toString(), "account" to account,
                    "type" to type, "name" to "${c.getString(1)} · $label"))
            }
        }
        return rows
    }

    // Only touch events identified by both this installation and the selected calendar.
    fun sync(selection: Map<*, *>, times: List<Long>) {
        val id = selection["id"] as String
        check(calendars().any { it["id"] == id && it["account"] == selection["account"] &&
            it["type"] == selection["type"] }) { "日历已不可用" }
        val tag = prefs.getString("tag", null) ?: UUID.randomUUID().toString().also {
            check(prefs.edit().putString("tag", it).commit())
        }
        val marker = "经期一记 · 预计首日（$tag）"
        val pending = times.filter { it > System.currentTimeMillis() }.toMutableSet()
        val ops = arrayListOf<ContentProviderOperation>()
        val filter = "${Events.CALENDAR_ID}=? AND ${Events.DESCRIPTION}=? AND " +
            "${Events.DELETED}=0 AND ${Events.DTSTART}>=?"
        val args = arrayOf(id, marker, System.currentTimeMillis().toString())
        checkNotNull(resolver.query(Events.CONTENT_URI, arrayOf(Events._ID, Events.DTSTART),
            filter, args, null)).use { c ->
            while (c.moveToNext()) {
                if (pending.remove(c.getLong(1))) continue
                val uri = ContentUris.withAppendedId(Events.CONTENT_URI, c.getLong(0))
                ops.add(ContentProviderOperation.newDelete(uri).build())
            }
        }
        for (start in pending) {
            val index = ops.size
            ops.add(ContentProviderOperation.newInsert(Events.CONTENT_URI)
                .withValue(Events.CALENDAR_ID, id.toLong())
                .withValue(Events.TITLE, "预计来潮首日")
                .withValue(Events.DESCRIPTION, marker)
                .withValue(Events.DTSTART, start)
                .withValue(Events.DTEND, start + 15 * 60_000L)
                .withValue(Events.EVENT_TIMEZONE, TimeZone.getDefault().id)
                .withValue(Events.ACCESS_LEVEL, Events.ACCESS_PRIVATE)
                .withValue(Events.AVAILABILITY, Events.AVAILABILITY_FREE)
                .withValue(Events.HAS_ALARM, 1).build())
            ops.add(ContentProviderOperation.newInsert(Reminders.CONTENT_URI)
                .withValueBackReference(Reminders.EVENT_ID, index)
                .withValue(Reminders.MINUTES, 0)
                .withValue(Reminders.METHOD, Reminders.METHOD_ALERT).build())
        }
        if (ops.isNotEmpty()) resolver.applyBatch(CalendarContract.AUTHORITY, ops)
    }
}
