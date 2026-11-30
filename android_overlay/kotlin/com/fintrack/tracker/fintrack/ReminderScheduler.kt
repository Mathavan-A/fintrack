package com.fintrack.tracker.fintrack

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import org.json.JSONArray

object ReminderScheduler {
    private const val PREFS = "fintrack_reminders"
    private const val KEY = "list"
    const val CHANNEL = "fintrack_reminders"
    const val ACTION = "com.fintrack.tracker.fintrack.REMIND"

    private fun pending(
        ctx: Context,
        id: Int,
        title: String?,
        body: String?,
        create: Boolean
    ): PendingIntent? {
        val i = Intent(ctx, ReminderReceiver::class.java).setAction(ACTION)
        if (title != null) i.putExtra("title", title)
        if (body != null) i.putExtra("body", body)
        i.putExtra("id", id)
        val flags = PendingIntent.FLAG_IMMUTABLE or
            (if (create) PendingIntent.FLAG_UPDATE_CURRENT else PendingIntent.FLAG_NO_CREATE)
        return PendingIntent.getBroadcast(ctx, id, i, flags)
    }

    /** Replace all scheduled reminders with the ones in [json]. */
    fun apply(ctx: Context, json: String) {
        val am = ctx.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val sp = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        try {
            val old = JSONArray(sp.getString(KEY, "[]"))
            for (i in 0 until old.length()) {
                val id = old.getJSONObject(i).getInt("id")
                val p = pending(ctx, id, null, null, false)
                if (p != null) {
                    am.cancel(p)
                    p.cancel()
                }
            }
        } catch (e: Exception) {
            // ignore
        }
        sp.edit().putString(KEY, json).apply()
        scheduleAll(ctx, am, json)
    }

    /** Re-create alarms after a reboot or app update. */
    fun restore(ctx: Context) {
        val am = ctx.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val sp = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        scheduleAll(ctx, am, sp.getString(KEY, "[]") ?: "[]")
    }

    private fun scheduleAll(ctx: Context, am: AlarmManager, json: String) {
        val now = System.currentTimeMillis()
        try {
            val arr = JSONArray(json)
            for (i in 0 until arr.length()) {
                val o = arr.getJSONObject(i)
                val ts = o.getLong("ts")
                if (ts <= now) continue
                val p = pending(
                    ctx,
                    o.getInt("id"),
                    o.optString("title", "FinTrack"),
                    o.optString("body", ""),
                    true
                ) ?: continue
                am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, ts, p)
            }
        } catch (e: Exception) {
            // ignore malformed data
        }
    }

    @Suppress("DEPRECATION")
    fun notifyNow(ctx: Context, title: String, body: String, id: Int, action: String? = null) {
        val nm = ctx.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= 26) {
            nm.createNotificationChannel(
                NotificationChannel(
                    CHANNEL,
                    "Bill & subscription reminders",
                    NotificationManager.IMPORTANCE_HIGH
                )
            )
        }
        val launch = ctx.packageManager.getLaunchIntentForPackage(ctx.packageName)
        if (launch != null && action != null) launch.putExtra("ft_action", action)
        val content: PendingIntent? = if (launch != null) {
            PendingIntent.getActivity(
                ctx, if (action != null) id else 0, launch,
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
            )
        } else null
        val res = ctx.resources.getIdentifier("ic_notify", "drawable", ctx.packageName)
        val icon = if (res != 0) res else ctx.applicationInfo.icon
        val b: Notification.Builder =
            if (Build.VERSION.SDK_INT >= 26) Notification.Builder(ctx, CHANNEL)
            else Notification.Builder(ctx)
        b.setSmallIcon(icon)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(Notification.BigTextStyle().bigText(body))
            .setAutoCancel(true)
        if (content != null) b.setContentIntent(content)
        nm.notify(id, b.build())
    }
}

class ReminderReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        ReminderScheduler.notifyNow(
            context,
            intent.getStringExtra("title") ?: "FinTrack",
            intent.getStringExtra("body") ?: "",
            intent.getIntExtra("id", 0)
        )
    }
}

class BootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val a = intent.action
        if (a == Intent.ACTION_BOOT_COMPLETED || a == Intent.ACTION_MY_PACKAGE_REPLACED) {
            ReminderScheduler.restore(context)
            Weekly.schedule(context)
        }
    }
}
