package com.fintrack.tracker.fintrack

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.database.sqlite.SQLiteDatabase
import java.util.Calendar
import java.util.Locale

/** Flags set from Flutter + the Sunday weekly summary. */
object Weekly {
    private const val PREFS = "fintrack_flags"
    private const val REQ = 777001
    const val ACTION = "com.fintrack.tracker.fintrack.WEEKLY"

    fun cashPromptOn(ctx: Context) =
        ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getBoolean("cashPrompt", true)

    fun setFlags(ctx: Context, weeklyOn: Boolean, hour: Int, cashPrompt: Boolean) {
        ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
            .putBoolean("weeklyOn", weeklyOn)
            .putInt("hour", hour)
            .putBoolean("cashPrompt", cashPrompt)
            .apply()
        schedule(ctx)
    }

    private fun pi(ctx: Context, create: Boolean): PendingIntent? {
        val i = Intent(ctx, WeeklyReceiver::class.java).setAction(ACTION)
        val f = PendingIntent.FLAG_IMMUTABLE or
            (if (create) PendingIntent.FLAG_UPDATE_CURRENT else PendingIntent.FLAG_NO_CREATE)
        return PendingIntent.getBroadcast(ctx, REQ, i, f)
    }

    /** Arm (or cancel) the next Sunday alarm. */
    fun schedule(ctx: Context) {
        val am = ctx.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val sp = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        pi(ctx, false)?.let { am.cancel(it); it.cancel() }
        if (!sp.getBoolean("weeklyOn", true)) return
        val hour = sp.getInt("hour", 9).coerceIn(0, 23)
        val c = Calendar.getInstance()
        c.set(Calendar.HOUR_OF_DAY, hour)
        c.set(Calendar.MINUTE, 0)
        c.set(Calendar.SECOND, 0)
        c.set(Calendar.MILLISECOND, 0)
        while (c.get(Calendar.DAY_OF_WEEK) != Calendar.SUNDAY ||
            c.timeInMillis <= System.currentTimeMillis()) {
            c.add(Calendar.DAY_OF_MONTH, 1)
        }
        val p = pi(ctx, true) ?: return
        am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, c.timeInMillis, p)
    }

    private fun rupees(v: Double): String =
        "\u20B9" + String.format(Locale.US, "%,.0f", v)

    fun post(ctx: Context) {
        try {
            val path = ctx.getDatabasePath("fintrack.db")
            if (!path.exists()) return
            val db = SQLiteDatabase.openDatabase(
                path.absolutePath, null, SQLiteDatabase.OPEN_READONLY)
            val since = System.currentTimeMillis() - 7L * 24 * 3600 * 1000
            val counted = HashMap<String, Boolean>()
            try {
                db.rawQuery("SELECT name, counted FROM cats", null).use {
                    while (it.moveToNext()) counted[it.getString(0)] = it.getInt(1) == 1
                }
            } catch (e: Exception) { /* table may not exist yet */ }
            val sums = LinkedHashMap<String, Double>()
            var total = 0.0
            var n = 0
            db.rawQuery(
                "SELECT category, SUM(amount), COUNT(*) FROM txns " +
                    "WHERE expense=1 AND ts>=? GROUP BY category ORDER BY SUM(amount) DESC",
                arrayOf(since.toString())
            ).use {
                while (it.moveToNext()) {
                    val cat = it.getString(0)
                    if (cat == "Self Transfer") continue
                    val ok = counted[cat] ?: (cat != "Cash & ATM")
                    if (!ok) continue
                    sums[cat] = it.getDouble(1)
                    total += it.getDouble(1)
                    n += it.getInt(2)
                }
            }
            db.close()
            val title = if (n == 0) "Your week with FinTrack"
            else "You spent " + rupees(total) + " this week"
            val body = if (n == 0) "No expenses recorded in the last 7 days."
            else sums.entries.take(6).joinToString("\n") {
                rupees(it.value) + " - " + it.key
            } + "\n" + n + " transactions"
            ReminderScheduler.notifyNow(ctx, title, body, 777002)
        } catch (e: Exception) {
            // best effort
        }
    }
}

class WeeklyReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (context.getSharedPreferences("fintrack_flags", Context.MODE_PRIVATE)
                .getBoolean("weeklyOn", true)) {
            Weekly.post(context)
        }
        Weekly.schedule(context)
    }
}
