package com.katsklub.app

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import kotlin.concurrent.thread

private object KatsPushDedupe {
    private const val PREFS_NAME = "kats_push_dedupe"
    private const val DEFAULT_TTL_MS = 24L * 60L * 60L * 1000L
    private const val MAX_ENTRIES = 150

    private val lock = Any()
    private var loaded = false
    private val seen = HashMap<String, Long>()

    fun isDuplicateAndMark(
        context: Context,
        keys: List<String>,
        ttlMs: Long = DEFAULT_TTL_MS,
    ): Boolean {
        val cleanKeys = keys.map { it.trim() }.filter { it.isNotEmpty() }.distinct()
        if (cleanKeys.isEmpty()) return false

        synchronized(lock) {
            val prefs = context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            if (!loaded) {
                for ((k, v) in prefs.all) {
                    val ts = (v as? Number)?.toLong()
                    if (ts != null) {
                        seen[k] = ts
                    }
                }
                loaded = true
            }

            val now = System.currentTimeMillis()
            for (key in cleanKeys) {
                val prev = seen[key]
                if (prev != null && (now - prev) < ttlMs) {
                    return true
                }
            }

            val editor = prefs.edit()
            for (key in cleanKeys) {
                seen[key] = now
                editor.putLong(key, now)
            }

            if (seen.size > MAX_ENTRIES) {
                val expiredKeys = seen.entries
                    .filter { (_, ts) -> (now - ts) >= DEFAULT_TTL_MS }
                    .map { it.key }
                for (k in expiredKeys) {
                    seen.remove(k)
                    editor.remove(k)
                }
                if (seen.size > MAX_ENTRIES) {
                    val toDrop = seen.entries
                        .sortedBy { it.value }
                        .take(seen.size - (MAX_ENTRIES - 30))
                        .map { it.key }
                    for (k in toDrop) {
                        seen.remove(k)
                        editor.remove(k)
                    }
                }
            }

            editor.apply()
            return false
        }
    }
}

class KatsPushReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        // IMPORTANT: Do NOT call abortBroadcast() on com.google.android.c2dm.intent.RECEIVE.
        // FirebaseInstanceIdReceiver (Google Play Services CloudMessagingReceiver) MUST still
        // run to acknowledge receipt (RESULT_OK + RPC ack) back to Google Play Services.
        // Aborting the broadcast leaves resultCode = RESULT_CANCELED, causing Play Services
        // to treat delivery as failed and repeatedly re-deliver the same message later.
        // Backend sends pure data-only FCM payloads so Firebase SDK will not display a duplicate.

        val data = intent.extras?.keySet()?.mapNotNull { key ->
            val value = intent.extras?.get(key)?.toString()
            if (value.isNullOrBlank()) null else key to value
        }?.toMap().orEmpty()
        if (data.isEmpty()) {
            return
        }

        // Ignore incoming push notifications if the user is currently logged out
        val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        val authToken = prefs.getString("flutter.katsklub_auth_token", null)?.trim()
        val sessionCookie = prefs.getString("flutter.katsklub_session_cookie", null)?.trim()
        val userJson = prefs.getString("flutter.katsklub_user", null)?.trim()
        if (authToken.isNullOrEmpty() && sessionCookie.isNullOrEmpty() && userJson.isNullOrEmpty()) {
            return
        }

        val powerManager = context.getSystemService(Context.POWER_SERVICE) as? android.os.PowerManager
        val keyguardManager = context.getSystemService(Context.KEYGUARD_SERVICE) as? android.app.KeyguardManager
        val isScreenOffOrLocked = (powerManager?.isInteractive == false) || (keyguardManager?.isKeyguardLocked == true)
        val isForegroundUnlocked = context.isKatsAppForeground() && !isScreenOffOrLocked

        val sentAt = data["sentAt"]?.toLongOrNull()
        val fcmMessageId = data["google.message_id"] ?: data["gcm.message_id"]
        val appContext = context.applicationContext

        // Dismiss ringing notification if caller hung up or call ended
        val rawType = data["type"]?.lowercase() ?: ""
        val callId = data["callId"] ?: data["call_id"]
        if (rawType == "call_ended" || rawType == "call_reject" || rawType == "call_cancel" || rawType == "call_timeout") {
            if (!callId.isNullOrBlank()) {
                appContext.cancelKatsCallNotification(callId)
            }
            return
        }

        // Handle incoming audio / video call (ignore stale call invites older than 3 minutes)
        val incomingCall = data.toKatsIncomingCall()
        if (incomingCall != null) {
            if (sentAt != null && (System.currentTimeMillis() - sentAt) > 180000) {
                return
            }
            val callKeys = mutableListOf("call:${incomingCall.callId}")
            if (!fcmMessageId.isNullOrBlank()) {
                callKeys.add("fcm:$fcmMessageId")
            }
            if (KatsPushDedupe.isDuplicateAndMark(appContext, callKeys, ttlMs = 5L * 60L * 1000L)) {
                return
            }
            if (isForegroundUnlocked) {
                return
            }

            // Turn on screen on Honor/Huawei/Android devices when call arrives
            try {
                @Suppress("DEPRECATION")
                val wakeLock = powerManager?.newWakeLock(
                    android.os.PowerManager.SCREEN_BRIGHT_WAKE_LOCK or
                    android.os.PowerManager.ACQUIRE_CAUSES_WAKEUP or
                    android.os.PowerManager.ON_AFTER_RELEASE,
                    "katsklub:incoming_call_screen_wake"
                )
                wakeLock?.acquire(20000)
            } catch (_: Throwable) {}

            val pendingResult = goAsync()
            thread(name = "kats-call-notification") {
                try {
                    appContext.showKatsCallNotification(incomingCall)
                } catch (_: Throwable) {
                } finally {
                    pendingResult.finish()
                }
            }
            return
        }

        val message = data.toKatsIncomingMessage()
        if (message != null) {
            val msgKeys = mutableListOf<String>()
            val msgId = data["messageId"] ?: data["message_id"]
            if (!msgId.isNullOrBlank()) {
                msgKeys.add("msg:$msgId")
            }
            if (!fcmMessageId.isNullOrBlank()) {
                msgKeys.add("fcm:$fcmMessageId")
            }
            if (msgKeys.isEmpty()) {
                msgKeys.add("msg_fb:${message.threadId}:${data["sentAt"].orEmpty()}:${message.body.hashCode()}")
            }
            if (KatsPushDedupe.isDuplicateAndMark(appContext, msgKeys)) {
                return
            }
            if (isForegroundUnlocked) {
                return
            }

            val pendingResult = goAsync()
            thread(name = "kats-message-notification") {
                try {
                    appContext.showKatsMessageNotification(message)
                } catch (_: Throwable) {
                } finally {
                    pendingResult.finish()
                }
            }
            return
        }

        val notification = data.toKatsIncomingNotification() ?: return
        val notifKeys = mutableListOf<String>()
        val notifId = data["notificationId"] ?: data["notification_id"]
        if (!notifId.isNullOrBlank()) {
            notifKeys.add("notif:$notifId")
        }
        if (!fcmMessageId.isNullOrBlank()) {
            notifKeys.add("fcm:$fcmMessageId")
        }
        if (notifKeys.isEmpty()) {
            notifKeys.add("soc_fb:${notification.tagKey}:${data["sentAt"].orEmpty()}:${notification.body.hashCode()}")
        }
        if (KatsPushDedupe.isDuplicateAndMark(appContext, notifKeys)) {
            return
        }
        if (isForegroundUnlocked) {
            return
        }

        val pendingResult = goAsync()
        thread(name = "kats-social-notification") {
            try {
                appContext.showKatsSocialNotification(notification)
            } catch (_: Throwable) {
            } finally {
                pendingResult.finish()
            }
        }
    }
}
