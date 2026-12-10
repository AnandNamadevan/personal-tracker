package com.smartreminder.smart_reminder

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.media.RingtoneManager
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import android.view.WindowManager
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// FlutterFragmentActivity (not FlutterActivity) is required by local_auth so
// the biometric prompt can attach to a FragmentActivity host.
class MainActivity : FlutterFragmentActivity() {
    private val channelName = "app/share"
    private var pendingSharedText: String? = null
    private var pendingShortcutAction: String? = null

    // Storage Access Framework "open a file" bridge (see the "app/files"
    // channel) — avoids pulling in the file_picker plugin.
    private val openDocRequest = 4711
    private var pendingFileResult: MethodChannel.Result? = null

    // System "pick a notification sound" for the yoga bell / next-pose chime.
    private val pickSoundRequest = 4712
    private var pendingSoundResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getSharedText" -> {
                        result.success(pendingSharedText)
                        pendingSharedText = null
                    }
                    "getPendingAction" -> {
                        result.success(pendingShortcutAction)
                        pendingShortcutAction = null
                    }
                    else -> result.notImplemented()
                }
            }
        captureSharedText(intent)
        captureShortcutAction(intent)

        // Publishes / removes a reminder's recorded voice clip as a system
        // notification sound (see VoiceSound).
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app/voice")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "registerSound" -> {
                        val path = call.argument<String>("path")
                        val key = call.argument<String>("key")
                        if (path == null || key == null) {
                            result.error("bad_args", "path and key are required", null)
                        } else {
                            result.success(VoiceSound.register(applicationContext, path, key))
                        }
                    }
                    "unregisterSound" -> {
                        val key = call.argument<String>("key")
                        if (key == null) {
                            result.error("bad_args", "key is required", null)
                        } else {
                            VoiceSound.unregister(applicationContext, key)
                            result.success(null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        // Opens the system document picker and hands the chosen file's text
        // back to Flutter — used by "Restore from backup" / "Import calendar".
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app/files")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "pickTextFile" -> {
                        if (pendingFileResult != null) {
                            result.error("busy", "A file picker is already open", null)
                        } else {
                            pendingFileResult = result
                            val pick = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                                addCategory(Intent.CATEGORY_OPENABLE)
                                type = "*/*"
                                putExtra(
                                    Intent.EXTRA_MIME_TYPES,
                                    arrayOf(
                                        "application/json",
                                        "text/plain",
                                        "text/calendar",
                                        "text/*",
                                        "application/octet-stream",
                                    ),
                                )
                            }
                            try {
                                startActivityForResult(pick, openDocRequest)
                            } catch (e: Exception) {
                                pendingFileResult = null
                                result.error("no_picker", "No file app available", null)
                            }
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        // Yoga interval bell (see YogaTimerService). Flutter polls "state".
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app/yoga")
            .setMethodCallHandler { call, result ->
                fun send(action: String, foreground: Boolean, extras: Intent.() -> Unit = {}) {
                    val i = Intent(this, YogaTimerService::class.java).setAction(action).apply(extras)
                    if (foreground && Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        startForegroundService(i)
                    } else {
                        startService(i)
                    }
                }
                when (call.method) {
                    "start" -> {
                        send(YogaTimerService.ACTION_START, true) {
                            putExtra("holdMs", (call.argument<Number>("holdMs") ?: 15000).toLong())
                            putExtra("restMs", (call.argument<Number>("restMs") ?: 0).toLong())
                            putExtra("totalRounds", (call.argument<Number>("totalRounds") ?: 0).toInt())
                            putExtra("readyMs", (call.argument<Number>("readyMs") ?: 0).toLong())
                            putExtra("sound", call.argument<String>("sound") ?: "message")
                            putExtra("soundUri", call.argument<String>("soundUri"))
                            putExtra("nextSound", call.argument<String>("nextSound") ?: "chime")
                            putExtra("nextUri", call.argument<String>("nextUri"))
                            putExtra("vibrate", call.argument<Boolean>("vibrate") ?: true)
                            putExtra("ticks", call.argument<Boolean>("ticks") ?: true)
                        }
                        result.success(null)
                    }
                    "skip" -> { if (YogaTimerService.running) send(YogaTimerService.ACTION_SKIP, false); result.success(null) }
                    "extend" -> {
                        if (YogaTimerService.running) send(YogaTimerService.ACTION_EXTEND, false) {
                            putExtra("ms", (call.argument<Number>("ms") ?: 10000).toLong())
                        }
                        result.success(null)
                    }
                    "pause" -> { if (YogaTimerService.running) send(YogaTimerService.ACTION_PAUSE, false); result.success(null) }
                    "resume" -> { if (YogaTimerService.running) send(YogaTimerService.ACTION_RESUME, false); result.success(null) }
                    "stop" -> { if (YogaTimerService.running) send(YogaTimerService.ACTION_STOP, false); result.success(null) }
                    "preview" -> {
                        send(YogaTimerService.ACTION_PREVIEW, false) {
                            putExtra("sound", call.argument<String>("sound") ?: "message")
                            putExtra("uri", call.argument<String>("uri"))
                            putExtra("which", call.argument<String>("which") ?: "bell")
                        }
                        result.success(null)
                    }
                    "pickSound" -> {
                        if (pendingSoundResult != null) {
                            result.error("busy", "A sound picker is already open", null)
                        } else {
                            pendingSoundResult = result
                            val current = call.argument<String>("uri")
                            val pick = Intent(RingtoneManager.ACTION_RINGTONE_PICKER).apply {
                                putExtra(RingtoneManager.EXTRA_RINGTONE_TYPE, RingtoneManager.TYPE_NOTIFICATION)
                                putExtra(RingtoneManager.EXTRA_RINGTONE_TITLE, call.argument<String>("title") ?: "Choose a sound")
                                putExtra(RingtoneManager.EXTRA_RINGTONE_SHOW_SILENT, false)
                                putExtra(RingtoneManager.EXTRA_RINGTONE_SHOW_DEFAULT, true)
                                if (current != null) {
                                    putExtra(RingtoneManager.EXTRA_RINGTONE_EXISTING_URI, Uri.parse(current))
                                }
                            }
                            try {
                                startActivityForResult(pick, pickSoundRequest)
                            } catch (e: Exception) {
                                pendingSoundResult = null
                                result.error("no_picker", "No sound picker on this phone", null)
                            }
                        }
                    }
                    "state" -> result.success(YogaTimerService.snapshot())
                    "clearFinished" -> { YogaTimerService.clearFinished(); result.success(null) }
                    "keepScreenOn" -> {
                        val on = call.argument<Boolean>("on") ?: false
                        if (on) window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        else window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }

        // Lets Settings show whether the OS may kill scheduled reminder
        // notifications in the background, and offer a one-tap fix.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app/battery")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "isIgnoringBatteryOptimizations" -> {
                        val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
                        result.success(pm.isIgnoringBatteryOptimizations(packageName))
                    }
                    "requestIgnoreBatteryOptimizations" -> {
                        val intent = Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS)
                        intent.data = Uri.parse("package:$packageName")
                        startActivity(intent)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == pickSoundRequest) {
            val cb = pendingSoundResult ?: return
            pendingSoundResult = null
            @Suppress("DEPRECATION")
            val uri: Uri? = data?.getParcelableExtra(RingtoneManager.EXTRA_RINGTONE_PICKED_URI)
            if (resultCode != Activity.RESULT_OK || uri == null) {
                cb.success(null) // cancelled
                return
            }
            val title = try {
                RingtoneManager.getRingtone(this, uri)?.getTitle(this)
            } catch (_: Exception) { null } ?: "Phone sound"
            cb.success(mapOf("uri" to uri.toString(), "title" to title))
            return
        }
        if (requestCode != openDocRequest) return
        val cb = pendingFileResult ?: return
        pendingFileResult = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            cb.success(null) // user cancelled
            return
        }
        try {
            val text = contentResolver.openInputStream(uri)?.use {
                it.readBytes().toString(Charsets.UTF_8)
            }
            cb.success(text)
        } catch (e: Exception) {
            cb.error("read_failed", "Could not read that file", null)
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        captureSharedText(intent)
        captureShortcutAction(intent)
    }

    // Pull plain text out of an ACTION_SEND intent so Flutter can turn it into
    // a reminder ("Share" from any app -> Smart Reminder).
    private fun captureSharedText(intent: Intent?) {
        if (intent?.action == Intent.ACTION_SEND && intent.type == "text/plain") {
            intent.getStringExtra(Intent.EXTRA_TEXT)?.let { pendingSharedText = it }
        }
    }

    // Launcher-icon long-press shortcuts (res/xml/shortcuts.xml) launch with
    // one of these custom actions instead of MAIN.
    private fun captureShortcutAction(intent: Intent?) {
        pendingShortcutAction = when (intent?.action) {
            "com.smartreminder.smart_reminder.ACTION_ADD_REMINDER" -> "add_reminder"
            "com.smartreminder.smart_reminder.ACTION_OPEN_TRACKER" -> "open_tracker"
            else -> pendingShortcutAction
        }
    }
}
