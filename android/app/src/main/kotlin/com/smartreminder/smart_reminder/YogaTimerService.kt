package com.smartreminder.smart_reminder

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.Ringtone
import android.media.RingtoneManager
import android.media.ToneGenerator
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.os.SystemClock
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.speech.tts.TextToSpeech
import java.util.Locale

/**
 * Yoga interval bell. A session is a small state machine:
 *
 *   READY (get ready) → HOLD (pose) → REST (change pose) → HOLD → … → done
 *
 * The user's chosen bell rings when a HOLD ends; a short "begin" chime marks
 * the start of every HOLD (after get-ready and after each rest), optionally
 * preceded by 3-2-1 ticks. With rest = 0 it's a plain repeating bell.
 *
 * Runs as a foreground service with a partial wake lock so it keeps going
 * with the screen off — a Dart Timer gets frozen by aggressive OEM battery
 * managers (ColorOS etc.). This object is the single source of truth; Flutter
 * polls [snapshot], and the notification's buttons act on it directly.
 */
class YogaTimerService : Service() {

    companion object {
        const val ACTION_START = "yoga.START"
        const val ACTION_PAUSE = "yoga.PAUSE"
        const val ACTION_RESUME = "yoga.RESUME"
        const val ACTION_STOP = "yoga.STOP"
        const val ACTION_SKIP = "yoga.SKIP"
        const val ACTION_EXTEND = "yoga.EXTEND"
        const val ACTION_PREVIEW = "yoga.PREVIEW"

        private const val CHANNEL_ID = "yoga_timer"
        private const val NOTIF_ID = 47110

        const val READY = "ready"
        const val HOLD = "hold"
        const val REST = "rest"

        // ---- configuration ----
        @Volatile var holdMs = 15_000L
        @Volatile var restMs = 0L
        @Volatile var totalRounds = 0 // 0 = no limit
        @Volatile var sound = "message"       // pose-done bell
        @Volatile var soundUri: String? = null
        @Volatile var nextSound = "chime"     // next-pose chime (end of rest)
        @Volatile var nextUri: String? = null
        @Volatile var vibrate = true
        @Volatile var ticks = true

        // ---- live state ----
        @Volatile var running = false
        @Volatile var paused = false
        @Volatile var finished = false
        @Volatile var phase = READY
        /** elapsedRealtime() at which the current phase ends (while running). */
        @Volatile private var phaseEndsAt = 0L
        @Volatile private var phaseLength = 0L
        /** Remaining ms of the phase, frozen while paused. */
        @Volatile private var pausedRemaining = 0L
        @Volatile private var pausedAt = 0L
        @Volatile private var roundsDone = 0
        /** Session clock (starts with the first pose; excludes pauses). */
        @Volatile private var sessionStart = 0L
        @Volatile private var pausedTotal = 0L
        @Volatile private var finishedElapsed = 0L

        fun phaseRemaining(): Long = when {
            !running -> 0
            paused -> pausedRemaining
            else -> (phaseEndsAt - SystemClock.elapsedRealtime()).coerceAtLeast(0)
        }

        fun sessionElapsed(): Long {
            if (finished && !running) return finishedElapsed
            if (!running || sessionStart == 0L) return 0
            val now = if (paused) pausedAt else SystemClock.elapsedRealtime()
            return (now - sessionStart - pausedTotal).coerceAtLeast(0)
        }

        fun snapshot(): Map<String, Any> = mapOf(
            "running" to running,
            "paused" to paused,
            "finished" to finished,
            "phase" to phase,
            "phaseRemainingMs" to phaseRemaining(),
            "phaseLengthMs" to phaseLength,
            "holdMs" to holdMs,
            "restMs" to restMs,
            "totalRounds" to totalRounds,
            "roundsDone" to roundsDone,
            "elapsedMs" to sessionElapsed(),
        )

        fun clearFinished() {
            if (!running) {
                finished = false
                roundsDone = 0
                finishedElapsed = 0
            }
        }
    }

    private val handler = Handler(Looper.getMainLooper())
    private var wakeLock: PowerManager.WakeLock? = null
    private var tone: ToneGenerator? = null
    private var tts: TextToSpeech? = null
    private var ttsReady = false
    private var ringtone: Ringtone? = null

    /** Which 3-2-1 ticks have already sounded in the current phase. */
    private var lastTickSecond = Int.MAX_VALUE

    private val tick = Runnable { onTick() }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_START -> start(intent)
            ACTION_PAUSE -> pause()
            ACTION_RESUME -> resume()
            ACTION_STOP -> stop(completed = false)
            ACTION_SKIP -> skip()
            ACTION_EXTEND -> extend(intent.getLongExtra("ms", 10_000L))
            ACTION_PREVIEW -> {
                val key = intent.getStringExtra("sound") ?: "message"
                val uri = intent.getStringExtra("uri")
                val isNext = intent.getStringExtra("which") == "next"
                if (key == "voice" && tts == null) {
                    // Initialise TTS for the preview without changing a running session.
                    val saved = sound
                    sound = "voice"; ensureSoundEngines(); sound = saved
                } else {
                    ensureSoundEngines()
                }
                // TTS needs a moment to initialise on the first preview.
                handler.postDelayed(
                    { play(key, uri, if (isNext) "Next pose" else "Rest") },
                    if (key == "voice") 700 else 0,
                )
                if (!running) handler.postDelayed({ if (!running) shutdown() }, 4_000)
            }
        }
        return START_NOT_STICKY
    }

    // ---- session control ----

    private fun start(intent: Intent) {
        handler.removeCallbacksAndMessages(null)
        holdMs = intent.getLongExtra("holdMs", 15_000L).coerceAtLeast(3_000L)
        restMs = intent.getLongExtra("restMs", 0L).coerceAtLeast(0L)
        totalRounds = intent.getIntExtra("totalRounds", 0).coerceAtLeast(0)
        sound = intent.getStringExtra("sound") ?: "message"
        soundUri = intent.getStringExtra("soundUri")
        nextSound = intent.getStringExtra("nextSound") ?: "chime"
        nextUri = intent.getStringExtra("nextUri")
        vibrate = intent.getBooleanExtra("vibrate", true)
        ticks = intent.getBooleanExtra("ticks", true)
        val readyMs = intent.getLongExtra("readyMs", 0L).coerceAtLeast(0L)

        running = true
        paused = false
        finished = false
        roundsDone = 0
        sessionStart = 0
        pausedTotal = 0
        finishedElapsed = 0

        startForegroundCompat()
        acquireWakeLock()
        ensureSoundEngines()

        if (readyMs > 0) enterPhase(READY, readyMs) else beginHold()
    }

    private fun pause() {
        if (!running || paused) return
        pausedRemaining = phaseRemaining()
        pausedAt = SystemClock.elapsedRealtime()
        paused = true
        handler.removeCallbacks(tick)
        updateNotification()
    }

    private fun resume() {
        if (!running || !paused) return
        val now = SystemClock.elapsedRealtime()
        if (sessionStart != 0L) pausedTotal += now - pausedAt
        phaseEndsAt = now + pausedRemaining
        paused = false
        updateNotification()
        reschedule()
    }

    /** "Start now": cut a get-ready / rest short and begin the next pose. */
    private fun skip() {
        if (!running || phase == HOLD) return
        if (paused) resume()
        beginHold()
    }

    /** "+10s": lengthen the current get-ready / rest. */
    private fun extend(ms: Long) {
        if (!running || phase == HOLD) return
        if (paused) {
            pausedRemaining += ms
        } else {
            phaseEndsAt += ms
        }
        phaseLength += ms
        lastTickSecond = Int.MAX_VALUE
        updateNotification()
        reschedule()
    }

    private fun stop(completed: Boolean) {
        if (running) {
            // A completed session already froze its time at the final bell.
            if (!completed) finishedElapsed = sessionElapsed()
            finished = completed || roundsDone > 0
        }
        running = false
        paused = false
        shutdown()
    }

    private fun shutdown() {
        handler.removeCallbacksAndMessages(null)
        wakeLock?.let { if (it.isHeld) it.release() }
        wakeLock = null
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            stopForeground(STOP_FOREGROUND_REMOVE)
        } else {
            @Suppress("DEPRECATION") stopForeground(true)
        }
        stopSelf()
    }

    // ---- phase machine ----

    private fun enterPhase(p: String, length: Long) {
        phase = p
        phaseLength = length
        phaseEndsAt = SystemClock.elapsedRealtime() + length
        lastTickSecond = Int.MAX_VALUE
        updateNotification()
        reschedule()
    }

    private fun beginHold() {
        if (sessionStart == 0L) sessionStart = SystemClock.elapsedRealtime()
        beginChime()
        enterPhase(HOLD, holdMs)
    }

    private fun onPhaseEnd() {
        when (phase) {
            READY, REST -> beginHold()
            HOLD -> {
                roundsDone++
                if (totalRounds in 1..roundsDone) {
                    bell(endOfSession = true)
                    finishedElapsed = sessionElapsed()
                    handler.postDelayed({ stop(completed = true) }, 3_000)
                    // Freeze the display at the end while the final bell rings.
                    phaseLength = 0
                    phaseEndsAt = SystemClock.elapsedRealtime()
                    return
                }
                bell(endOfSession = false)
                if (restMs > 0) enterPhase(REST, restMs) else beginHold()
            }
        }
    }

    /** Runs at each phase boundary and at each 3-2-1 tick before a pose. */
    private fun onTick() {
        if (!running || paused) return
        val remaining = phaseEndsAt - SystemClock.elapsedRealtime()
        if (remaining <= 0) {
            onPhaseEnd()
            return
        }
        if (ticks && phase != HOLD) {
            val sec = ((remaining + 999) / 1000).toInt() // 3, 2, 1
            if (sec in 1..3 && sec < lastTickSecond) {
                lastTickSecond = sec
                countTick(sec)
            }
        }
        reschedule()
    }

    private fun reschedule() {
        handler.removeCallbacks(tick)
        if (!running || paused) return
        val now = SystemClock.elapsedRealtime()
        val remaining = phaseEndsAt - now
        var next = remaining
        if (ticks && phase != HOLD) {
            // Next whole-second mark at 3s, 2s or 1s before the end.
            for (s in 3 downTo 1) {
                val at = remaining - s * 1000L
                if (at > 0 && s < lastTickSecond) { next = at; break }
            }
        }
        handler.postDelayed(tick, next.coerceAtLeast(0))
    }

    // ---- sound ----

    private fun ensureSoundEngines() {
        if (tone == null) {
            tone = try { ToneGenerator(AudioManager.STREAM_MUSIC, 100) } catch (_: Exception) { null }
        }
        if ((sound == "voice" || nextSound == "voice") && tts == null) {
            tts = TextToSpeech(applicationContext) { status ->
                ttsReady = status == TextToSpeech.SUCCESS
                if (ttsReady) {
                    tts?.language = Locale.getDefault()
                    tts?.setAudioAttributes(mediaAttrs())
                }
            }
        }
    }

    private fun mediaAttrs() = AudioAttributes.Builder()
        .setUsage(AudioAttributes.USAGE_MEDIA)
        .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
        .build()

    private fun anyVoice() = (sound == "voice" || nextSound == "voice") && ttsReady

    /**
     * Plays one of the selectable sounds. [key] is chime / message / beep /
     * double / voice / custom; [uri] is the phone sound picked for "custom";
     * [spoken] is what the voice guide says.
     */
    private fun play(key: String, uri: String?, spoken: String) {
        when (key) {
            "chime" -> tone?.startTone(ToneGenerator.TONE_PROP_ACK, 300)
            "beep" -> tone?.startTone(ToneGenerator.TONE_PROP_BEEP, 220)
            "double" -> {
                tone?.startTone(ToneGenerator.TONE_PROP_BEEP, 150)
                handler.postDelayed({ tone?.startTone(ToneGenerator.TONE_PROP_BEEP, 150) }, 260)
            }
            "voice" -> if (ttsReady) speak(spoken) else tone?.startTone(ToneGenerator.TONE_PROP_ACK, 300)
            "custom" -> playRingtone(uri?.let { Uri.parse(it) })
            else -> playRingtone(null) // "message": the phone's default notification sound
        }
    }

    /** Pose start ("go"): after get-ready and after every rest. */
    private fun beginChime() {
        play(nextSound, nextUri, if (roundsDone == 0) "Begin" else "Next pose")
        if (vibrate) buzz(longArrayOf(0, 120))
    }

    /** Soft tick for the 3-2-1 lead-in to a pose. */
    private fun countTick(sec: Int) {
        if (nextSound == "voice" && ttsReady) speak("$sec")
        else tone?.startTone(ToneGenerator.TONE_PROP_BEEP, 80)
    }

    /** The pose-done bell. */
    private fun bell(endOfSession: Boolean) {
        if (vibrate) buzz(if (endOfSession) longArrayOf(0, 300, 150, 300, 150, 500) else longArrayOf(0, 250))
        if (endOfSession) {
            tone?.startTone(ToneGenerator.TONE_PROP_BEEP2, 250)
            handler.postDelayed({ tone?.startTone(ToneGenerator.TONE_PROP_BEEP2, 250) }, 450)
            handler.postDelayed({ tone?.startTone(ToneGenerator.TONE_PROP_ACK, 600) }, 900)
            if (anyVoice()) handler.postDelayed({ speak("Session complete. Well done.") }, 1_700)
            return
        }
        play(sound, soundUri, if (restMs > 0) "Rest" else "$roundsDone")
    }

    private fun speak(text: String) {
        tts?.speak(text, TextToSpeech.QUEUE_FLUSH, null, "yoga")
    }

    private val stopRingtone = Runnable { ringtone?.stop() }

    /** A phone sound ([uri], or the default notification sound when null),
     *  routed through the media stream so it plays with the ringer on silent.
     *  Cut off after 4s so a long ringtone can't drown out the next cue. */
    private fun playRingtone(uri: Uri?) {
        try {
            handler.removeCallbacks(stopRingtone)
            ringtone?.stop()
            val u = uri ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION)
            val rt = RingtoneManager.getRingtone(applicationContext, u)
            if (rt == null) {
                tone?.startTone(ToneGenerator.TONE_PROP_BEEP, 220); return
            }
            rt.audioAttributes = mediaAttrs()
            rt.play()
            ringtone = rt
            handler.postDelayed(stopRingtone, 4_000)
        } catch (_: Exception) {
            tone?.startTone(ToneGenerator.TONE_PROP_BEEP, 220)
        }
    }

    private fun buzz(pattern: LongArray) {
        val vib: Vibrator? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            (getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as? VibratorManager)?.defaultVibrator
        } else {
            @Suppress("DEPRECATION") getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
        }
        vib ?: return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            vib.vibrate(VibrationEffect.createWaveform(pattern, -1))
        } else {
            @Suppress("DEPRECATION") vib.vibrate(pattern, -1)
        }
    }

    // ---- foreground plumbing ----

    private fun acquireWakeLock() {
        if (wakeLock?.isHeld == true) return
        val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
        wakeLock = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "smartreminder:yoga").apply {
            setReferenceCounted(false)
            acquire(4 * 60 * 60 * 1000L) // hard cap: 4 hours
        }
    }

    private fun roundLabel(): String {
        val current = roundsDone + 1
        return if (totalRounds > 0) "Pose $current of $totalRounds" else "Pose $current"
    }

    private fun statusTitle(): String = when {
        paused -> "Paused"
        phase == READY -> "Get ready"
        phase == REST -> "Rest · change pose"
        else -> "Hold the pose"
    }

    private fun buildNotification(): Notification {
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            nm.getNotificationChannel(CHANNEL_ID) == null
        ) {
            nm.createNotificationChannel(
                NotificationChannel(CHANNEL_ID, "Yoga timer", NotificationManager.IMPORTANCE_LOW).apply {
                    description = "Shown while the yoga interval bell is running"
                    setSound(null, null)
                    enableVibration(false)
                }
            )
        }
        val piFlags = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        val open = PendingIntent.getActivity(
            this, 0, packageManager.getLaunchIntentForPackage(packageName), piFlags,
        )
        fun action(act: String, req: Int) = PendingIntent.getService(
            this, req, Intent(this, YogaTimerService::class.java).setAction(act), piFlags,
        )
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION") Notification.Builder(this)
        }
        val next = if (phase == REST || phase == READY) "Next: ${roundLabel()}" else roundLabel()
        builder.setSmallIcon(R.drawable.ic_launcher_monochrome)
            .setContentTitle("🧘 ${statusTitle()}")
            .setContentText(next)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setContentIntent(open)
        // A live countdown to the end of the current phase.
        if (running && !paused && Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            val endWall = System.currentTimeMillis() + phaseRemaining()
            builder.setWhen(endWall).setShowWhen(true).setUsesChronometer(true)
                .setChronometerCountDown(true)
        } else {
            builder.setShowWhen(false)
        }
        if (running) {
            if (paused) {
                builder.addAction(Notification.Action.Builder(null, "Resume", action(ACTION_RESUME, 2)).build())
            } else {
                builder.addAction(Notification.Action.Builder(null, "Pause", action(ACTION_PAUSE, 1)).build())
            }
            if (phase != HOLD) {
                builder.addAction(Notification.Action.Builder(null, "Start now", action(ACTION_SKIP, 4)).build())
            }
            builder.addAction(Notification.Action.Builder(null, "Stop", action(ACTION_STOP, 3)).build())
        }
        return builder.build()
    }

    private fun startForegroundCompat() {
        val n = buildNotification()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(NOTIF_ID, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK)
        } else {
            startForeground(NOTIF_ID, n)
        }
    }

    private fun updateNotification() {
        if (!running) return
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        nm.notify(NOTIF_ID, buildNotification())
    }

    override fun onDestroy() {
        handler.removeCallbacksAndMessages(null)
        wakeLock?.let { if (it.isHeld) it.release() }
        running = false
        paused = false
        ringtone?.stop()
        tone?.release(); tone = null
        tts?.shutdown(); tts = null
        super.onDestroy()
    }
}
