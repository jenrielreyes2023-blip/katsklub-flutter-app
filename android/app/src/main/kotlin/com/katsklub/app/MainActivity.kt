package com.katsklub.app

import android.app.NotificationManager
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.media.MediaScannerConnection
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.provider.MediaStore
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.io.IOException

private const val KATS_NOTIFICATION_TAP_CHANNEL = "com.katsklub.app/notification_taps"
private const val KATS_VOICE_ROOM_SERVICE_CHANNEL = "com.katsklub.app/voice_room_service"
private const val KATS_MEDIA_SAVE_CHANNEL = "com.katsklub.app/media_save"

class MainActivity : AudioServiceActivity() {
    private var notificationTapChannel: MethodChannel? = null
    private var pendingNotificationTapData: Map<String, String>? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        applyCallWindowFlags(intent)
        pendingNotificationTapData = extractKatsNotificationTapData(intent)
        super.onCreate(savedInstanceState)
        ensureKatsMessageChannel()
        ensureKatsSocialChannel()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        notificationTapChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            KATS_NOTIFICATION_TAP_CHANNEL,
        ).apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "getInitialNotificationData" -> {
                        val data = pendingNotificationTapData
                        pendingNotificationTapData = null
                        result.success(data)
                    }
                    "clearAllNotifications" -> {
                        val notificationManager =
                            getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                        notificationManager.cancelAll()
                        result.success(true)
                    }
                    "clearMessageNotification" -> {
                        val threadId = call.argument<String>("threadId")?.trim()
                        if (!threadId.isNullOrEmpty()) {
                            val notificationManager =
                                getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                            notificationManager.cancel(katsNotificationId(threadId))
                        }
                        result.success(true)
                    }
                    "clearCallNotification" -> {
                        val callId = call.argument<String>("callId")
                        if (!callId.isNullOrEmpty()) {
                            cancelKatsCallNotification(callId)
                        } else {
                            val notificationManager =
                                getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                            notificationManager.cancelAll()
                        }
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
        }

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            KATS_VOICE_ROOM_SERVICE_CHANNEL,
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> {
                    val roomId = call.argument<String>("roomId")
                    val title = call.argument<String>("title")
                    val text = call.argument<String>("text")
                    VoiceRoomService.start(applicationContext, roomId, title, text)
                    result.success(true)
                }
                "stop" -> {
                    VoiceRoomService.stop(applicationContext)
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            KATS_MEDIA_SAVE_CHANNEL,
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "saveImageToGallery" -> {
                    val bytes = call.argument<ByteArray>("bytes")
                    val rawFileName = call.argument<String>("fileName")?.trim().orEmpty()
                    val fileName = rawFileName
                        .substringAfterLast('/')
                        .substringAfterLast('\\')
                        .ifBlank { "katsklub_${System.currentTimeMillis()}.jpg" }
                    val mimeType = call.argument<String>("mimeType")?.trim()
                        ?.takeIf { it.isNotEmpty() } ?: "image/jpeg"
                    if (bytes == null || bytes.isEmpty()) {
                        result.error("invalid_args", "Image bytes are empty.", null)
                        return@setMethodCallHandler
                    }
                    Thread {
                        try {
                            saveImageToGallery(bytes, fileName, mimeType)
                            runOnUiThread { result.success(true) }
                        } catch (e: Exception) {
                            runOnUiThread {
                                result.error(
                                    "save_failed",
                                    e.message ?: "Failed to save image.",
                                    null,
                                )
                            }
                        }
                    }.start()
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun saveImageToGallery(
        bytes: ByteArray,
        fileName: String,
        mimeType: String,
    ) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val values = ContentValues().apply {
                put(MediaStore.Images.Media.DISPLAY_NAME, fileName)
                put(MediaStore.Images.Media.MIME_TYPE, mimeType)
                put(
                    MediaStore.Images.Media.RELATIVE_PATH,
                    "${Environment.DIRECTORY_PICTURES}/KatsKlub",
                )
                put(MediaStore.Images.Media.IS_PENDING, 1)
            }
            val resolver = applicationContext.contentResolver
            val uri = resolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values)
                ?: throw IOException("Failed to create MediaStore entry")
            try {
                resolver.openOutputStream(uri)?.use { stream ->
                    stream.write(bytes)
                    stream.flush()
                } ?: throw IOException("Failed to open output stream")

                val doneValues = ContentValues().apply {
                    put(MediaStore.Images.Media.IS_PENDING, 0)
                }
                resolver.update(uri, doneValues, null, null)
            } catch (e: Exception) {
                resolver.delete(uri, null, null)
                throw e
            }
        } else {
            @Suppress("DEPRECATION")
            val picturesDir =
                Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_PICTURES)
            val targetDir = File(picturesDir, "KatsKlub")
            if (!targetDir.exists() && !targetDir.mkdirs()) {
                throw IOException("Failed to create Pictures/KatsKlub directory")
            }
            val targetFile = uniqueTargetFile(targetDir, fileName)
            FileOutputStream(targetFile).use { stream ->
                stream.write(bytes)
                stream.flush()
            }
            MediaScannerConnection.scanFile(
                applicationContext,
                arrayOf(targetFile.absolutePath),
                arrayOf(mimeType),
                null,
            )
        }
    }

    private fun uniqueTargetFile(dir: File, fileName: String): File {
        var candidate = File(dir, fileName)
        if (!candidate.exists()) return candidate
        val dot = fileName.lastIndexOf('.')
        val stem = if (dot > 0) fileName.substring(0, dot) else fileName
        val ext = if (dot > 0) fileName.substring(dot) else ""
        var counter = 1
        while (candidate.exists()) {
            candidate = File(dir, "${stem}_$counter$ext")
            counter++
        }
        return candidate
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        applyCallWindowFlags(intent)

        val data = extractKatsNotificationTapData(intent) ?: return
        val channel = notificationTapChannel
        if (channel == null) {
            pendingNotificationTapData = data
        } else {
            channel.invokeMethod("notificationTap", data)
        }
    }

    private fun applyCallWindowFlags(intent: Intent?) {
        val callAction = intent?.getStringExtra(EXTRA_CALL_ACTION)
        if (!callAction.isNullOrEmpty()) {
            val callId = intent?.getStringExtra(EXTRA_CALL_ID)
            // DO NOT cancel the notification if callAction is "incoming"!
            // Only cancel if user explicitly pressed "accept" or "decline"
            if ((callAction == "accept" || callAction == "decline") && !callId.isNullOrEmpty()) {
                cancelKatsCallNotification(callId)
            }

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
                setShowWhenLocked(true)
                setTurnScreenOn(true)
                val keyguardManager = getSystemService(Context.KEYGUARD_SERVICE) as? android.app.KeyguardManager
                keyguardManager?.requestDismissKeyguard(this, null)
            }
            @Suppress("DEPRECATION")
            window.addFlags(
                android.view.WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                android.view.WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON or
                android.view.WindowManager.LayoutParams.FLAG_DISMISS_KEYGUARD or
                android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
            )
        }
    }

    private fun extractKatsNotificationTapData(intent: Intent?): Map<String, String>? {
        val extras = intent?.extras ?: return null
        val data = mutableMapOf<String, String>()

        fun copyExtra(sourceKey: String, targetKey: String = sourceKey) {
            val value = extras.get(sourceKey)?.toString()?.trim()
            if (!value.isNullOrEmpty()) {
                data[targetKey] = value
            }
        }

        copyExtra("type")
        copyExtra("postId")
        copyExtra("commentId")
        copyExtra("username")
        copyExtra("roomId")
        copyExtra(KATS_EXTRA_THREAD_ID, "threadId")
        copyExtra(EXTRA_CALL_ACTION, "callAction")
        copyExtra(EXTRA_CALL_ID, "callId")
        copyExtra(EXTRA_CALLER_ID, "callerId")
        copyExtra(EXTRA_CALL_IS_VIDEO, "isVideo")
        copyExtra(EXTRA_THREAD_ID, "callThreadId")
        copyExtra("callerName", "callerName")
        copyExtra("callerAvatar", "callerAvatar")

        if (data.containsKey("callAction")) {
            data["type"] = "call_action"
        } else if (!data.containsKey("type") && data.containsKey("threadId")) {
            data["type"] = "message"
        }

        return data.takeIf { it.isNotEmpty() }
    }
}
