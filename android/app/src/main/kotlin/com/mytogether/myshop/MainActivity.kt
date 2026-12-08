package com.mytogether.myshop

import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.MediaPlayer
import android.os.Bundle
import androidx.core.view.WindowCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity: FlutterActivity() {
    private val alertLock = Any()
    private var alertMediaPlayer: MediaPlayer? = null
    private var savedAlarmVol: Int? = null
    private var alarmSessionGen: Long = 0L

    private fun stopNativeAlertLocked(audioManager: AudioManager?, restoreVolume: Boolean) {
        val player = alertMediaPlayer
        alertMediaPlayer = null
        if (player != null) {
            try {
                if (player.isPlaying) {
                    player.stop()
                }
            } catch (_: Exception) {}
            try {
                player.reset()
            } catch (_: Exception) {}
            try {
                player.release()
            } catch (_: Exception) {}
        }
        if (restoreVolume && audioManager != null) {
            val prev = savedAlarmVol
            savedAlarmVol = null
            if (prev != null && prev >= 0) {
                try {
                    val maxAlarm = audioManager.getStreamMaxVolume(AudioManager.STREAM_ALARM)
                    audioManager.setStreamVolume(
                        AudioManager.STREAM_ALARM,
                        prev.coerceIn(0, maxAlarm),
                        0
                    )
                } catch (_: Exception) {}
            }
        }
    }

    private fun ensureAudibleAlarmLocked(
        audioManager: AudioManager,
        minFraction: Double
    ): MutableMap<String, Any> {
        try {
            if (audioManager.mode != AudioManager.MODE_NORMAL) {
                audioManager.mode = AudioManager.MODE_NORMAL
            }
        } catch (_: Exception) {}

        val maxAlarm = audioManager.getStreamMaxVolume(AudioManager.STREAM_ALARM)
        var currentAlarm = audioManager.getStreamVolume(AudioManager.STREAM_ALARM)
        if (savedAlarmVol == null) {
            savedAlarmVol = currentAlarm
        }
        val prevAlarm = savedAlarmVol ?: currentAlarm
        if (maxAlarm > 0) {
            val targetAlarm = (maxAlarm * minFraction).toInt().coerceAtLeast(1).coerceAtMost(maxAlarm)
            if (currentAlarm < targetAlarm) {
                try {
                    audioManager.setStreamVolume(AudioManager.STREAM_ALARM, targetAlarm, 0)
                    currentAlarm = audioManager.getStreamVolume(AudioManager.STREAM_ALARM)
                } catch (_: Exception) {}
            }
        }

        val currentMedia = audioManager.getStreamVolume(AudioManager.STREAM_MUSIC)
        val maxMedia = audioManager.getStreamMaxVolume(AudioManager.STREAM_MUSIC)
        return mutableMapOf(
            "available" to true,
            "previousAlarmVol" to prevAlarm,
            "alarmVol" to currentAlarm,
            "alarmMax" to maxAlarm,
            "mediaVol" to currentMedia,
            "mediaMax" to maxMedia,
            "ringerMode" to audioManager.ringerMode,
            "sessionGen" to alarmSessionGen
        )
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        // Enable edge-to-edge for Android 15+ (required to avoid Play Console warning)
        WindowCompat.setDecorFitsSystemWindows(window, false)
        super.onCreate(savedInstanceState)
        if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.O_MR1) {
            setShowWhenLocked(true)
            setTurnScreenOn(true)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        val activeCallChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.mytogether/active_call")
        ActiveCallService.onEndCallFromNotification = {
            runOnUiThread {
                activeCallChannel.invokeMethod("endCallFromNotification", null)
            }
        }
        activeCallChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> {
                    val callerName = call.argument<String>("callerName") ?: "Ongoing Call"
                    val baseTime   = call.argument<Number>("baseTime")?.toLong() ?: 0L
                    val intent = Intent(this, ActiveCallService::class.java).apply {
                        putExtra("callerName", callerName)
                        putExtra("baseTime",   baseTime)
                    }
                    if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.O) {
                        startForegroundService(intent)
                    } else {
                        startService(intent)
                    }
                    result.success(null)
                }
                "update" -> {
                    val callerName = call.argument<String>("callerName") ?: "Ongoing Call"
                    val baseTime   = call.argument<Number>("baseTime")?.toLong() ?: 0L
                    val intent = Intent(this, ActiveCallService::class.java).apply {
                        putExtra("callerName", callerName)
                        putExtra("baseTime",   baseTime)
                    }
                    if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.O) {
                        startForegroundService(intent)
                    } else {
                        startService(intent)
                    }
                    result.success(null)
                }
                "stop" -> {
                    val intent = Intent(this, ActiveCallService::class.java)
                    stopService(intent)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }

        val alertAudioChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.mytogether/alert_audio")
        alertAudioChannel.setMethodCallHandler { call, result ->
            val audioManager = getSystemService(Context.AUDIO_SERVICE) as? AudioManager
            if (audioManager == null) {
                result.success(mapOf("available" to false))
                return@setMethodCallHandler
            }
            when (call.method) {
                "ensureAudibleAlarm" -> {
                    val minFraction = (call.argument<Double>("minFraction") ?: 0.85).coerceIn(0.1, 1.0)
                    val info = synchronized(alertLock) {
                        alarmSessionGen += 1
                        ensureAudibleAlarmLocked(audioManager, minFraction)
                    }
                    result.success(info)
                }
                "restoreAlarmVolume" -> {
                    val prevVol = call.argument<Int>("previousAlarmVol")
                    val reqGen = call.argument<Number>("sessionGen")?.toLong()
                    synchronized(alertLock) {
                        if (reqGen == null || reqGen == alarmSessionGen) {
                            val volToRestore = prevVol ?: savedAlarmVol
                            savedAlarmVol = null
                            if (volToRestore != null && volToRestore >= 0) {
                                try {
                                    val maxAlarm = audioManager.getStreamMaxVolume(AudioManager.STREAM_ALARM)
                                    audioManager.setStreamVolume(
                                        AudioManager.STREAM_ALARM,
                                        volToRestore.coerceIn(0, maxAlarm),
                                        0
                                    )
                                } catch (_: Exception) {}
                            }
                        }
                    }
                    result.success(true)
                }
                "playAlertSound" -> {
                    val rawName = call.argument<String>("rawName") ?: "alert"
                    val assetPath = call.argument<String>("assetPath")
                    val loop = call.argument<Boolean>("loop") ?: true
                    val minFraction = (call.argument<Double>("minFraction") ?: 0.85).coerceIn(0.1, 1.0)
                    try {
                        val info = synchronized(alertLock) {
                            // Always tear down any existing alert MediaPlayer cleanly first so two alerts can never overlap.
                            stopNativeAlertLocked(audioManager, restoreVolume = false)
                            alarmSessionGen += 1
                            val statusInfo = ensureAudibleAlarmLocked(audioManager, minFraction)
                            val alarmVol = (statusInfo["alarmVol"] as? Int) ?: 0
                            val alarmMax = (statusInfo["alarmMax"] as? Int) ?: 0
                            val useMediaFallback = alarmVol == 0 || alarmMax <= 0

                            val attrs = AudioAttributes.Builder()
                                .setUsage(
                                    if (useMediaFallback) AudioAttributes.USAGE_MEDIA
                                    else AudioAttributes.USAGE_ALARM
                                )
                                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                                .build()

                            val mp = MediaPlayer()
                            try {
                                mp.setAudioAttributes(attrs)
                                var loaded = false
                                if (!assetPath.isNullOrEmpty()) {
                                    try {
                                        assets.openFd("flutter_assets/$assetPath").use { afd ->
                                            mp.setDataSource(afd.fileDescriptor, afd.startOffset, afd.length)
                                            loaded = true
                                        }
                                    } catch (_: Exception) {}
                                }
                                if (!loaded) {
                                    val rawResId = resources.getIdentifier(rawName, "raw", packageName)
                                    if (rawResId == 0) {
                                        throw IllegalStateException("Raw sound resource '$rawName' not found")
                                    }
                                    resources.openRawResourceFd(rawResId).use { afd ->
                                        mp.setDataSource(afd.fileDescriptor, afd.startOffset, afd.length)
                                    }
                                }
                                mp.isLooping = loop
                                mp.setVolume(1.0f, 1.0f)
                                if (!loop) {
                                    mp.setOnCompletionListener { player ->
                                        synchronized(alertLock) {
                                            if (alertMediaPlayer === player) {
                                                stopNativeAlertLocked(audioManager, restoreVolume = true)
                                            }
                                        }
                                    }
                                }
                                mp.setOnErrorListener { player, _, _ ->
                                    synchronized(alertLock) {
                                        if (alertMediaPlayer === player) {
                                            stopNativeAlertLocked(audioManager, restoreVolume = true)
                                        }
                                    }
                                    true
                                }
                                mp.prepare()
                                mp.start()
                                alertMediaPlayer = mp
                            } catch (t: Throwable) {
                                try { mp.release() } catch (_: Exception) {}
                                throw t
                            }

                            statusInfo["started"] = true
                            statusInfo["useMediaFallback"] = useMediaFallback
                            statusInfo
                        }
                        result.success(info)
                    } catch (e: Exception) {
                        result.error("ALERT_AUDIO_ERROR", e.message ?: "Failed to play alert audio", null)
                    }
                }
                "stopAlertSound" -> {
                    synchronized(alertLock) {
                        alarmSessionGen += 1
                        stopNativeAlertLocked(audioManager, restoreVolume = true)
                    }
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onDestroy() {
        synchronized(alertLock) {
            alarmSessionGen += 1
            val audioManager = getSystemService(Context.AUDIO_SERVICE) as? AudioManager
            stopNativeAlertLocked(audioManager, restoreVolume = true)
        }
        ActiveCallService.onEndCallFromNotification = null
        super.onDestroy()
    }
}
