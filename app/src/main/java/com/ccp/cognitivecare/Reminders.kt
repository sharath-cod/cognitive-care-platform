package com.ccp.cognitivecare

import android.app.AlarmManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.app.Notification
import org.json.JSONArray
import java.time.OffsetDateTime

/** Works out the next time a reminder should ring, following its RRULE (FREQ + optional INTERVAL). */
fun nextOccurrence(r: Reminder, now: OffsetDateTime = OffsetDateTime.now()): OffsetDateTime? {
    if (!r.isActive) return null
    val start = Time.parse(r.scheduledAt)
    val rule = r.recurrenceRule ?: return if (start.isAfter(now)) start else null
    val parts = rule.split(";").filter { it.contains("=") }.associate { it.substringBefore("=") to it.substringAfter("=") }
    val interval = (parts["INTERVAL"]?.toLongOrNull() ?: 1L).coerceAtLeast(1L)
    var t = start
    var guard = 0
    while (!t.isAfter(now) && guard++ < 5000) {
        t = when (parts["FREQ"]) {
            "DAILY" -> t.plusDays(interval)
            "WEEKLY" -> t.plusWeeks(interval)
            "MONTHLY" -> t.plusMonths(interval)
            "YEARLY" -> t.plusYears(interval)
            else -> return null
        }
    }
    return if (t.isAfter(now)) t else null
}

object ReminderScheduler {
    const val CHANNEL = "reminders"

    fun ensureChannel(ctx: Context) {
        val nm = ctx.getSystemService(NotificationManager::class.java)
        if (nm.getNotificationChannel(CHANNEL) == null) {
            nm.createNotificationChannel(
                NotificationChannel(CHANNEL, "Reminders", NotificationManager.IMPORTANCE_HIGH)
                    .apply { description = "Medicine, meals, appointments and events" })
        }
    }

    private fun pending(ctx: Context, id: String, title: String? = null, notes: String? = null): PendingIntent {
        val i = Intent(ctx, ReminderReceiver::class.java).putExtra("id", id)
        if (title != null) i.putExtra("title", title).putExtra("notes", notes)
        return PendingIntent.getBroadcast(ctx, id.hashCode(), i, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
    }

    /** Cancels old alarms and schedules the next ring of every active reminder of the signed-in patient. */
    fun rescheduleAll(ctx: Context) {
        val store = LocalStore(ctx)
        val am = ctx.getSystemService(AlarmManager::class.java)
        store.alarmIds.forEach { am.cancel(pending(ctx, it)) }
        val pid = store.patientId ?: run { store.alarmIds = emptySet(); return }
        val arr = JSONArray(store.get(pid, "reminders") ?: "[]")
        val scheduled = mutableSetOf<String>()
        for (i in 0 until arr.length()) {
            val r = Reminder.from(arr.getJSONObject(i))
            val at = nextOccurrence(r) ?: continue
            am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at.toInstant().toEpochMilli(),
                pending(ctx, r.id, r.title, r.notes))
            scheduled += r.id
        }
        store.alarmIds = scheduled
    }
}

class ReminderReceiver : BroadcastReceiver() {
    override fun onReceive(ctx: Context, intent: Intent) {
        ReminderScheduler.ensureChannel(ctx)
        val title = intent.getStringExtra("title") ?: "Reminder"
        val open = PendingIntent.getActivity(
            ctx, 0, ctx.packageManager.getLaunchIntentForPackage(ctx.packageName) ?: Intent(),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        val n = Notification.Builder(ctx, ReminderScheduler.CHANNEL)
            .setSmallIcon(android.R.drawable.ic_popup_reminder)
            .setContentTitle(title)
            .setContentText(intent.getStringExtra("notes") ?: "It is time.")
            .setContentIntent(open)
            .setAutoCancel(true)
            .build()
        ctx.getSystemService(NotificationManager::class.java)
            .notify((intent.getStringExtra("id") ?: title).hashCode(), n)
        ReminderScheduler.rescheduleAll(ctx) // queue the next repeat
    }
}

class BootReceiver : BroadcastReceiver() {
    override fun onReceive(ctx: Context, intent: Intent) {
        if (intent.action == Intent.ACTION_BOOT_COMPLETED) ReminderScheduler.rescheduleAll(ctx)
    }
}
