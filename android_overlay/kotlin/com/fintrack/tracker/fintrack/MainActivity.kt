package com.fintrack.tracker.fintrack

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import android.provider.Telephony
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        @Volatile var pendingAction: String? = null
    }

    override fun onCreate(savedInstanceState: android.os.Bundle?) {
        super.onCreate(savedInstanceState)
        intent?.getStringExtra("ft_action")?.let { pendingAction = it }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        intent.getStringExtra("ft_action")?.let { pendingAction = it }
    }

    private var pendingResult: MethodChannel.Result? = null
    private var pendingNotif: MethodChannel.Result? = null

    private fun hasPost(): Boolean =
        if (Build.VERSION.SDK_INT >= 33)
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
                PackageManager.PERMISSION_GRANTED
        else true

    private fun hasSms(): Boolean =
        checkSelfPermission(Manifest.permission.READ_SMS) ==
            PackageManager.PERMISSION_GRANTED &&
            checkSelfPermission(Manifest.permission.RECEIVE_SMS) ==
            PackageManager.PERMISSION_GRANTED

    private fun notifEnabled(): Boolean {
        val s = Settings.Secure.getString(contentResolver, "enabled_notification_listeners")
        return s != null && s.contains(packageName)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "fintrack/native")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "status" ->
                        result.success(
                            mapOf(
                                "sms" to hasSms(),
                                "notif" to notifEnabled(),
                                "post" to hasPost()
                            )
                        )

                    "requestSms" -> {
                        if (hasSms()) {
                            result.success(true)
                        } else {
                            pendingResult?.success(false)
                            pendingResult = result
                            requestPermissions(
                                arrayOf(
                                    Manifest.permission.READ_SMS,
                                    Manifest.permission.RECEIVE_SMS
                                ),
                                101
                            )
                        }
                    }

                    "readInbox" -> {
                        val since = (call.argument<Any>("since") as? Number)?.toLong() ?: 0L
                        if (!hasSms()) {
                            result.success(ArrayList<Map<String, Any>>())
                        } else {
                            Thread {
                                val out = ArrayList<Map<String, Any>>()
                                try {
                                    val c = contentResolver.query(
                                        Telephony.Sms.Inbox.CONTENT_URI,
                                        arrayOf("address", "body", "date"),
                                        "date > ?",
                                        arrayOf(since.toString()),
                                        "date DESC"
                                    )
                                    c?.use {
                                        var n = 0
                                        while (it.moveToNext() && n < 3000) {
                                            val body = it.getString(1) ?: ""
                                            if (Store.MONEY.containsMatchIn(body)) {
                                                out.add(
                                                    mapOf(
                                                        "src" to "sms",
                                                        "sender" to (it.getString(0) ?: ""),
                                                        "body" to body,
                                                        "ts" to it.getLong(2)
                                                    )
                                                )
                                                n++
                                            }
                                        }
                                    }
                                } catch (e: Exception) {
                                    // ignore, return what we have
                                }
                                runOnUiThread { result.success(out) }
                            }.start()
                        }
                    }

                    "requestNotifPermission" -> {
                        if (hasPost()) {
                            result.success(true)
                        } else {
                            pendingNotif?.success(false)
                            pendingNotif = result
                            requestPermissions(
                                arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                                102
                            )
                        }
                    }

                    "scheduleReminders" -> {
                        val json = call.argument<String>("json") ?: "[]"
                        ReminderScheduler.apply(this, json)
                        result.success(true)
                    }

                    "setFlags" -> {
                        Weekly.setFlags(
                            this,
                            call.argument<Boolean>("weeklyOn") ?: true,
                            call.argument<Int>("hour") ?: 9,
                            call.argument<Boolean>("cashPrompt") ?: true
                        )
                        result.success(true)
                    }

                    "takeAction" -> {
                        val a = pendingAction
                        pendingAction = null
                        result.success(a)
                    }

                    "testReminder" -> {
                        ReminderScheduler.notifyNow(
                            this,
                            "FinTrack reminders work",
                            "You will get alerts like this before your bills and subscriptions.",
                            1
                        )
                        result.success(true)
                    }

                    "drainPending" -> result.success(Store.drain(this))

                    "openNotifAccess" -> {
                        startActivity(
                            Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS)
                                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        )
                        result.success(true)
                    }

                    "openAppSettings" -> {
                        startActivity(
                            Intent(
                                Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                                Uri.parse("package:$packageName")
                            ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        )
                        result.success(true)
                    }

                    else -> result.notImplemented()
                }
            }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == 101) {
            pendingResult?.success(hasSms())
            pendingResult = null
        }
        if (requestCode == 102) {
            pendingNotif?.success(hasPost())
            pendingNotif = null
        }
    }
}
