package com.example.core

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import com.example.MainActivity
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import java.io.File
import kotlin.concurrent.thread

// фоновый сервис встроенного torrserver
class TorrServerService : Service() {

    private var process: Process? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            stopTorrServer()
            stopForeground(STOP_FOREGROUND_REMOVE)
            stopSelf()
            return START_NOT_STICKY
        }

        val port = intent?.getIntExtra(EXTRA_PORT, DEFAULT_PORT) ?: DEFAULT_PORT
        ensureChannel()
        val notif = buildNotification(port)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(NOTIF_ID, notif, ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
        } else {
            startForeground(NOTIF_ID, notif)
        }

        startTorrServer(port)
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        stopTorrServer()
        super.onDestroy()
    }

    private fun startTorrServer(port: Int) {
        if (isProcessAlive()) {
            _isRunning.value = true
            return
        }
        val bin = locateBinary(this)
        if (bin == null) {
            AppLogger.warn("Встроенный libtorrserver.so не найден в nativeLibraryDir")
            _isRunning.value = false
            stopSelf()
            return
        }

        val dataDir = File(filesDir, "torrserver").apply { mkdirs() }
        try {
            val pb = ProcessBuilder(
                bin.absolutePath,
                "-p", port.toString(),
                "-i", "127.0.0.1",
                "-d", dataDir.absolutePath
            )
            pb.directory(dataDir)
            pb.environment()["GODEBUG"] = "madvdontneed=1"
            pb.redirectErrorStream(true)
            val proc = pb.start()
            process = proc
            _isRunning.value = true
            AppLogger.info("Встроенный TorrServer запущен на 127.0.0.1:$port")

            thread(name = "torrserver-log", isDaemon = true) {
                try {
                    proc.inputStream.bufferedReader().useLines { lines ->
                        lines.forEach { line ->
                            if (line.isNotBlank() && (line.contains("error", true) || line.contains("listen", true))) {
                                AppLogger.info("TorrServer: ${line.take(180)}")
                            }
                        }
                    }
                } catch (_: Exception) {
                } finally {
                    val code = runCatching { proc.exitValue() }.getOrNull()
                    if (process === proc) {
                        process = null
                        _isRunning.value = false
                    }
                    AppLogger.info("Встроенный TorrServer остановлен (код ${code ?: -1})")
                }
            }
        } catch (e: Exception) {
            _isRunning.value = false
            AppLogger.error("Ошибка запуска встроенного TorrServer: ${e.message}")
            stopSelf()
        }
    }

    private fun stopTorrServer() {
        val proc = process ?: return
        process = null
        _isRunning.value = false
        try {
            proc.destroy()
        } catch (_: Exception) {
        }
    }

    private fun isProcessAlive(): Boolean {
        val proc = process ?: return false
        return try {
            proc.exitValue()
            false
        } catch (_: IllegalThreadStateException) {
            true
        }
    }

    private fun ensureChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val nm = getSystemService(NotificationManager::class.java) ?: return
            if (nm.getNotificationChannel(CHANNEL_ID) == null) {
                val ch = NotificationChannel(
                    CHANNEL_ID,
                    "Встроенный TorrServer",
                    NotificationManager.IMPORTANCE_LOW
                ).apply {
                    description = "Фоновая работа локального TorrServer"
                    setShowBadge(false)
                }
                nm.createNotificationChannel(ch)
            }
        }
    }

    private fun buildNotification(port: Int): Notification {
        val openIntent = PendingIntent.getActivity(
            this,
            0,
            Intent(this, MainActivity::class.java),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
        val stopIntent = PendingIntent.getService(
            this,
            1,
            Intent(this, TorrServerService::class.java).apply { action = ACTION_STOP },
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(android.R.drawable.stat_sys_download_done)
            .setContentTitle("AnimeStream TorrServer")
            .setContentText("Работает локально на 127.0.0.1:$port")
            .setContentIntent(openIntent)
            .setOngoing(true)
            .setSilent(true)
            .addAction(0, "Стоп", stopIntent)
            .build()
    }

    companion object {
        const val DEFAULT_PORT = 8090
        private const val CHANNEL_ID = "animestream_torrserver"
        private const val NOTIF_ID = 4109
        private const val ACTION_STOP = "com.example.torrserver.STOP"
        private const val EXTRA_PORT = "port"

        private val _isRunning = MutableStateFlow(false)
        val isRunning: StateFlow<Boolean> = _isRunning.asStateFlow()

        fun locateBinary(context: Context): File? {
            val dir = context.applicationInfo.nativeLibraryDir ?: return null
            val bin = File(dir, "libtorrserver.so")
            return if (bin.exists() && bin.canExecute()) bin else if (bin.exists()) bin else null
        }

        fun hasEmbeddedBinary(context: Context): Boolean = locateBinary(context) != null

        fun parseLocalPort(url: String): Int? {
            val cleaned = url.trim().lowercase()
            if (!cleaned.startsWith("http://127.0.0.1") && !cleaned.startsWith("http://localhost")) {
                return null
            }
            return runCatching {
                val uri = android.net.Uri.parse(url.trim())
                if (uri.port > 0) uri.port else DEFAULT_PORT
            }.getOrDefault(DEFAULT_PORT)
        }

        fun start(context: Context, port: Int = DEFAULT_PORT) {
            if (!hasEmbeddedBinary(context)) return
            val intent = Intent(context, TorrServerService::class.java).apply {
                putExtra(EXTRA_PORT, port)
            }
            ContextCompat.startForegroundService(context, intent)
        }

        fun stop(context: Context) {
            val intent = Intent(context, TorrServerService::class.java).apply {
                action = ACTION_STOP
            }
            context.startService(intent)
        }
    }
}
