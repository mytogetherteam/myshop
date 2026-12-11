package com.mytogether.myshop

import android.Manifest
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothClass
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothSocket
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.MediaPlayer
import android.os.Build
import android.os.Bundle
import androidx.core.content.ContextCompat
import androidx.core.view.WindowCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.IOException
import java.util.UUID
import java.util.concurrent.Executors

class MainActivity: FlutterActivity() {
    companion object {
        private val SPP_UUID: UUID = UUID.fromString("00001101-0000-1000-8000-00805F9B34FB")
    }

    private val btPrintExecutor = Executors.newSingleThreadExecutor()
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

        val btPrinterChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.mytogether/bluetooth_printer")
        btPrinterChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "getBondedDevices" -> {
                    if (!hasBluetoothConnectPermission()) {
                        result.error("BT_PERMISSION_DENIED", "Bluetooth permission not granted.", null)
                        return@setMethodCallHandler
                    }
                    val adapter = getBluetoothAdapter()
                    if (adapter == null) {
                        result.error("BT_UNAVAILABLE", "This device does not support Bluetooth.", null)
                        return@setMethodCallHandler
                    }
                    if (!adapter.isEnabled) {
                        result.error("BT_DISABLED", "Bluetooth is turned OFF. Please enable Bluetooth.", null)
                        return@setMethodCallHandler
                    }
                    try {
                        @Suppress("MissingPermission")
                        val bonded = adapter.bondedDevices?.map { dev ->
                            val majorClass = dev.bluetoothClass?.majorDeviceClass ?: 0
                            mapOf(
                                "name" to (dev.name ?: "Bluetooth Device"),
                                "mac" to (dev.address ?: ""),
                                "isPrinter" to (majorClass == BluetoothClass.Device.Major.IMAGING)
                            )
                        }?.sortedWith(
                            compareByDescending<Map<String, Any>> { it["isPrinter"] as Boolean }
                                .thenBy { (it["name"] as String).lowercase() }
                        ) ?: emptyList()
                        result.success(bonded)
                    } catch (e: SecurityException) {
                        result.error("BT_PERMISSION_DENIED", e.message ?: "Bluetooth permission denied.", null)
                    } catch (e: Exception) {
                        result.error("BT_ERROR", e.message ?: "Failed to list paired Bluetooth devices.", null)
                    }
                }
                "printBytes" -> {
                    val mac = call.argument<String>("mac")?.trim() ?: ""
                    val name = call.argument<String>("name")?.trim() ?: ""
                    val bytes = call.argument<ByteArray>("bytes")
                    if (bytes == null || bytes.isEmpty()) {
                        result.error("BT_INVALID_DATA", "No print bytes supplied.", null)
                        return@setMethodCallHandler
                    }
                    if (!hasBluetoothConnectPermission()) {
                        result.error("BT_PERMISSION_DENIED", "Bluetooth permission not granted.", null)
                        return@setMethodCallHandler
                    }
                    val adapter = getBluetoothAdapter()
                    if (adapter == null) {
                        result.error("BT_UNAVAILABLE", "This device does not support Bluetooth.", null)
                        return@setMethodCallHandler
                    }
                    if (!adapter.isEnabled) {
                        result.error("BT_DISABLED", "Bluetooth is turned OFF. Please enable Bluetooth.", null)
                        return@setMethodCallHandler
                    }
                    btPrintExecutor.execute {
                        try {
                            sendBytesOverBluetoothSpp(adapter, mac, name, bytes)
                            runOnUiThread { result.success(true) }
                        } catch (e: Exception) {
                            val msg = e.message ?: "Bluetooth print failed."
                            runOnUiThread { result.error("BT_PRINT_ERROR", msg, null) }
                        }
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun getBluetoothAdapter(): BluetoothAdapter? {
        val manager = getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager
        return manager?.adapter
    }

    private fun hasBluetoothConnectPermission(): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            ContextCompat.checkSelfPermission(this, Manifest.permission.BLUETOOTH_CONNECT) ==
                PackageManager.PERMISSION_GRANTED
        } else {
            true
        }
    }

    @Suppress("MissingPermission")
    private fun sendBytesOverBluetoothSpp(
        adapter: BluetoothAdapter,
        mac: String,
        name: String,
        bytes: ByteArray
    ) {
        val device: BluetoothDevice = when {
            mac.isNotEmpty() && BluetoothAdapter.checkBluetoothAddress(mac.uppercase()) -> {
                adapter.getRemoteDevice(mac.uppercase())
            }
            name.isNotEmpty() -> {
                adapter.bondedDevices?.firstOrNull {
                    (it.name ?: "").equals(name, ignoreCase = true)
                } ?: adapter.bondedDevices?.firstOrNull {
                    (it.name ?: "").contains(name, ignoreCase = true)
                } ?: throw IOException("Paired Bluetooth printer '$name' not found. Please pair it in Android Bluetooth Settings.")
            }
            else -> throw IOException("No Bluetooth printer MAC address or name configured.")
        }

        try {
            if (adapter.isDiscovering) {
                adapter.cancelDiscovery()
            }
        } catch (_: Exception) {}

        var socket: BluetoothSocket? = null
        try {
            socket = connectBluetoothPrinterSocket(device)
            val out = socket.outputStream
            val chunkSize = 512
            var offset = 0
            while (offset < bytes.size) {
                val len = minOf(chunkSize, bytes.size - offset)
                out.write(bytes, offset, len)
                out.flush()
                offset += len
                if (offset < bytes.size) {
                    Thread.sleep(15)
                }
            }
            // Give the printer's Bluetooth buffer time to drain the final cut command before closing.
            Thread.sleep(250)
        } finally {
            try { socket?.outputStream?.flush() } catch (_: Exception) {}
            try { socket?.close() } catch (_: Exception) {}
        }
    }

    @Suppress("MissingPermission")
    private fun connectBluetoothPrinterSocket(device: BluetoothDevice): BluetoothSocket {
        // 1. Standard secure SPP RFCOMM socket
        try {
            val s = device.createRfcommSocketToServiceRecord(SPP_UUID)
            s.connect()
            return s
        } catch (_: Exception) {}

        // 2. Insecure SPP RFCOMM socket (widely used by 58mm/80mm thermal printers)
        try {
            val s = device.createInsecureRfcommSocketToServiceRecord(SPP_UUID)
            s.connect()
            return s
        } catch (_: Exception) {}

        // 3. Channel 1 RFCOMM fallback for printers with non-standard SDP records
        try {
            val method = device.javaClass.getMethod("createRfcommSocket", Int::class.javaPrimitiveType)
            val s = method.invoke(device, 1) as BluetoothSocket
            s.connect()
            return s
        } catch (e: Exception) {
            throw IOException(
                "Could not connect to Bluetooth printer '${device.name ?: device.address}'. Ensure it is powered ON, paired, and within range."
            )
        }
    }

    override fun onDestroy() {
        try { btPrintExecutor.shutdownNow() } catch (_: Exception) {}
        synchronized(alertLock) {
            alarmSessionGen += 1
            val audioManager = getSystemService(Context.AUDIO_SERVICE) as? AudioManager
            stopNativeAlertLocked(audioManager, restoreVolume = true)
        }
        ActiveCallService.onEndCallFromNotification = null
        super.onDestroy()
    }
}
