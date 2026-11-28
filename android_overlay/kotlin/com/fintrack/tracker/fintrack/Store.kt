package com.fintrack.tracker.fintrack

import android.content.Context
import org.json.JSONArray
import org.json.JSONObject

/** Small on-device queue shared by the SMS receiver, the notification listener and Flutter. */
object Store {
    /** Only messages that mention a rupee amount are kept. */
    val MONEY = Regex("(rs\\.?|inr|₹)\\s*[0-9]", RegexOption.IGNORE_CASE)

    private const val PREFS = "fintrack_queue"
    private const val KEY = "q"
    private const val MAX = 1500

    @Synchronized
    fun add(ctx: Context, src: String, sender: String, body: String, ts: Long) {
        val sp = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val old = try {
            JSONArray(sp.getString(KEY, "[]"))
        } catch (e: Exception) {
            JSONArray()
        }
        val arr = JSONArray()
        val start = if (old.length() >= MAX) old.length() - MAX + 1 else 0
        for (i in start until old.length()) arr.put(old.get(i))
        val o = JSONObject()
        o.put("src", src)
        o.put("sender", sender)
        o.put("body", body)
        o.put("ts", ts)
        arr.put(o)
        sp.edit().putString(KEY, arr.toString()).apply()
    }

    @Synchronized
    fun drain(ctx: Context): List<Map<String, Any>> {
        val sp = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val arr = try {
            JSONArray(sp.getString(KEY, "[]"))
        } catch (e: Exception) {
            JSONArray()
        }
        sp.edit().putString(KEY, "[]").commit()
        val out = ArrayList<Map<String, Any>>()
        for (i in 0 until arr.length()) {
            val o = arr.optJSONObject(i) ?: continue
            out.add(
                mapOf(
                    "src" to o.optString("src", "sms"),
                    "sender" to o.optString("sender", ""),
                    "body" to o.optString("body", ""),
                    "ts" to o.optLong("ts", System.currentTimeMillis())
                )
            )
        }
        return out
    }
}
