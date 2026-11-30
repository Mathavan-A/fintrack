package com.fintrack.tracker.fintrack

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.provider.Telephony

class SmsReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Telephony.Sms.Intents.SMS_RECEIVED_ACTION) return
        val msgs = Telephony.Sms.Intents.getMessagesFromIntent(intent) ?: return
        if (msgs.isEmpty()) return
        val sender = msgs[0].originatingAddress ?: ""
        val body = msgs.joinToString("") { it.messageBody ?: "" }
        if (!Store.MONEY.containsMatchIn(body)) return
        Store.add(context, "sms", sender, body, System.currentTimeMillis())
        if (Weekly.cashPromptOn(context) &&
            Regex("(?i)\\b(withdrawn|withdrawal|atm wdl|cash wdl)\\b").containsMatchIn(body) &&
            Regex("(?i)\\b(debited|withdrawn|withdrawal|wdl)\\b").containsMatchIn(body)) {
            val m = Regex("(?i)(?:rs\\.?|inr|\u20B9)\\s*([0-9][0-9,]*(?:\\.[0-9]+)?)").find(body)
            val amt = m?.groupValues?.get(1)?.replace(",", "")?.substringBefore('.') ?: ""
            if (amt.isNotEmpty()) {
                ReminderScheduler.notifyNow(
                    context,
                    "Cash withdrawn \u20B9$amt",
                    "How did you spend it? Tap to log your cash expense.",
                    (System.currentTimeMillis() % 100000).toInt() + 800000,
                    "addCash|$amt"
                )
            }
        }
    }
}
