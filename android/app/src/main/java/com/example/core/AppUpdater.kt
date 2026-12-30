package com.example.core

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import com.example.BuildConfig
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import okhttp3.OkHttpClient
import okhttp3.Request
import org.json.JSONObject
import java.io.File
import java.io.FileOutputStream

data class UpdateInfo(
    val version: String,
    val tagName: String,
    val downloadUrl: String,
    val assetName: String,
    val sizeBytes: Long
)

sealed class UpdateInstallResult {
    data object LaunchedInstaller : UpdateInstallResult()
    data object NeedsInstallPermission : UpdateInstallResult()
    data class Error(val message: String) : UpdateInstallResult()
}

// проверка и установка обновлений из github releases
object AppUpdater {
    private const val RELEASES_LATEST_URL = "https://api.github.com/repos/Savvy08/AnimeStream/releases/latest"
    private const val ALLOWED_DOWNLOAD_PREFIX = "https://github.com/Savvy08/AnimeStream/releases/download/"

    suspend fun checkLatest(okHttp: OkHttpClient): Result<UpdateInfo?> = withContext(Dispatchers.IO) {
        runCatching {
            val req = Request.Builder()
                .url(RELEASES_LATEST_URL)
                .header("Accept", "application/vnd.github+json")
                .header("User-Agent", "AnimeStream-Android/${BuildConfig.VERSION_NAME}")
                .build()
            okHttp.newCall(req).execute().use { resp ->
                if (!resp.isSuccessful) {
                    throw IllegalStateException("GitHub вернул HTTP ${resp.code}")
                }
                val body = resp.body?.string().orEmpty()
                val json = JSONObject(body)
                val tag = json.optString("tag_name").trim()
                val remoteVer = tag.removePrefix("v").removePrefix("V")
                if (remoteVer.isEmpty() || !isNewerVersion(remoteVer, BuildConfig.VERSION_NAME)) {
                    return@use null
                }
                val assets = json.optJSONArray("assets") ?: return@use null
                for (i in 0 until assets.length()) {
                    val a = assets.getJSONObject(i)
                    val name = a.optString("name")
                    val url = a.optString("browser_download_url")
                    if (name.endsWith(".apk", ignoreCase = true) && url.startsWith(ALLOWED_DOWNLOAD_PREFIX)) {
                        return@use UpdateInfo(
                            version = remoteVer,
                            tagName = tag,
                            downloadUrl = url,
                            assetName = name,
                            sizeBytes = a.optLong("size", 0L)
                        )
                    }
                }
                null
            }
        }
    }

    suspend fun downloadAndInstall(
        context: Context,
        okHttp: OkHttpClient,
        info: UpdateInfo,
        onProgress: (Float) -> Unit
    ): UpdateInstallResult = withContext(Dispatchers.IO) {
        if (!info.downloadUrl.startsWith(ALLOWED_DOWNLOAD_PREFIX)) {
            return@withContext UpdateInstallResult.Error("Недопустимый адрес загрузки")
        }
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                !context.packageManager.canRequestPackageInstalls()
            ) {
                withContext(Dispatchers.Main) {
                    val permIntent = Intent(
                        Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                        Uri.parse("package:${context.packageName}")
                    ).apply { addFlags(Intent.FLAG_ACTIVITY_NEW_TASK) }
                    context.startActivity(permIntent)
                }
                return@withContext UpdateInstallResult.NeedsInstallPermission
            }

            val updatesDir = File(context.cacheDir, "updates").apply { mkdirs() }
            updatesDir.listFiles()?.forEach { it.delete() }
            val safeName = info.assetName.replace(Regex("[^A-Za-z0-9._-]"), "_")
            val target = File(updatesDir, safeName)

            val req = Request.Builder()
                .url(info.downloadUrl)
                .header("User-Agent", "AnimeStream-Android/${BuildConfig.VERSION_NAME}")
                .build()

            okHttp.newCall(req).execute().use { resp ->
                if (!resp.isSuccessful) {
                    return@withContext UpdateInstallResult.Error("Ошибка скачивания: HTTP ${resp.code}")
                }
                val stream = resp.body?.byteStream()
                    ?: return@withContext UpdateInstallResult.Error("Пустой ответ от GitHub")
                val total = resp.body?.contentLength()?.takeIf { it > 0 } ?: info.sizeBytes
                var written = 0L
                val buf = ByteArray(32 * 1024)
                FileOutputStream(target).use { out ->
                    while (true) {
                        val read = stream.read(buf)
                        if (read <= 0) break
                        out.write(buf, 0, read)
                        written += read
                        if (total > 0) {
                            onProgress((written.toFloat() / total.toFloat()).coerceIn(0f, 1f))
                        }
                    }
                }
            }

            if (target.length() < 100_000L) {
                target.delete()
                return@withContext UpdateInstallResult.Error("Скачанный APK поврежден")
            }
            val header = target.inputStream().use { ins ->
                val b = ByteArray(2)
                ins.read(b)
                b
            }
            if (header[0] != 0x50.toByte() || header[1] != 0x4B.toByte()) {
                target.delete()
                return@withContext UpdateInstallResult.Error("Файл не является APK")
            }

            onProgress(1f)
            val apkUri = FileProvider.getUriForFile(
                context,
                "${context.packageName}.fileprovider",
                target
            )
            withContext(Dispatchers.Main) {
                val installIntent = Intent(Intent.ACTION_VIEW).apply {
                    setDataAndType(apkUri, "application/vnd.android.package-archive")
                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
                context.startActivity(installIntent)
            }
            UpdateInstallResult.LaunchedInstaller
        } catch (e: Exception) {
            AppLogger.error("Ошибка обновления APK: ${e.message}")
            UpdateInstallResult.Error(e.message ?: "Не удалось скачать обновление")
        }
    }

    fun isNewerVersion(remote: String, current: String): Boolean {
        val r = remote.split(".", "-", "+").mapNotNull { it.toIntOrNull() }
        val c = current.split(".", "-", "+").mapNotNull { it.toIntOrNull() }
        val max = maxOf(r.size, c.size)
        for (i in 0 until max) {
            val rv = r.getOrElse(i) { 0 }
            val cv = c.getOrElse(i) { 0 }
            if (rv != cv) return rv > cv
        }
        return false
    }
}
