package com.example.data.local

import android.content.Context
import android.net.Uri
import com.example.data.model.AppSettings
import com.example.data.model.AppThemeMode
import com.example.data.model.AppWorkspace
import com.example.data.model.LibrarySortOrder
import com.example.data.model.MetadataProvider
import com.example.data.model.PlayerMode
import com.example.data.model.TorrentFileStat
import com.example.data.model.TorrentRecord
import com.example.data.model.WatchStatus
import com.example.data.model.YummyAuthMode
import com.example.data.model.YummyLibraryEntry
import com.example.data.model.YummyProfile
import com.example.data.model.formatDuration
import org.json.JSONArray
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

data class ImportedBackup(
    val settings: AppSettings?,
    val profile: YummyProfile?,
    val yummyEntries: List<YummyLibraryEntry>,
    val torrents: List<TorrentRecord>
)

object BackupManager {
    private val isoFormat = SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss'Z'", Locale.US)

    fun buildJsonBackup(
        settings: AppSettings,
        profile: YummyProfile,
        yummyEntries: List<YummyLibraryEntry>,
        torrents: List<TorrentRecord>
    ): String {
        val root = JSONObject()
        root.put("version", 1)
        root.put("exportedAt", isoFormat.format(Date()))

        val state = JSONObject()
        state.put("themeMode", settings.themeMode.rawValue)
        state.put("activeWorkspace", settings.activeWorkspace.rawValue)
        state.put("sortOrder", settings.sortOrder.rawValue)
        state.put("combineWorkspaces", settings.combineWorkspaces)
        state.put("animationsEnabled", settings.animationsEnabled)
        state.put("lightweightMode", settings.lightweightMode)
        state.put("showTimecodesButton", settings.showTimecodesButton)
        state.put("selectedIconId", settings.selectedIconId)
        state.put("metadataProvider", settings.metadataProvider.rawValue)
        state.put("torrServerUrl", settings.torrServerUrl)
        state.put("jacRedUrl", settings.jacRedUrl)
        state.put("ramCacheSizeMB", settings.ramCacheSizeMb)
        state.put("playerMode", settings.playerMode.rawValue)
        state.put("adBlockEnabled", settings.adBlockEnabled)

        val profObj = JSONObject().apply {
            put("mode", profile.mode.rawValue)
            if (profile.userId != null) put("userId", profile.userId)
            put("nickname", profile.nickname)
            if (profile.avatarUrl != null) put("avatarURL", profile.avatarUrl)
            if (profile.accessToken != null) put("accessToken", profile.accessToken)
            if (profile.lastSyncAtMillis != null) put("lastSyncAt", isoFormat.format(Date(profile.lastSyncAtMillis)))
        }
        state.put("yummyProfile", profObj)

        val yummyArr = JSONArray()
        yummyEntries.forEach { e ->
            yummyArr.put(
                JSONObject().apply {
                    put("id", e.id)
                    put("title", e.title)
                    put("originalTitle", e.originalTitle)
                    put("posterURL", e.posterUrl ?: JSONObject.NULL)
                    put("score", e.score ?: JSONObject.NULL)
                    put("year", e.year ?: JSONObject.NULL)
                    put("status", e.status.rawValue)
                    put("watchedEpisodes", e.watchedEpisodes)
                    put("totalEpisodes", e.totalEpisodes ?: JSONObject.NULL)
                    put("updatedAt", e.updatedAtMillis)
                }
            )
        }
        state.put("yummyLibrary", yummyArr)

        val torrArr = JSONArray()
        torrents.forEach { t ->
            val filesArr = JSONArray()
            t.files.forEach { f ->
                filesArr.put(
                    JSONObject().apply {
                        put("id", f.id)
                        put("path", f.path)
                        put("length", f.length)
                        if (f.durationSeconds != null) put("durationSeconds", f.durationSeconds)
                    }
                )
            }
            torrArr.put(
                JSONObject().apply {
                    put("hash", t.hash)
                    put("title", t.title)
                    put("posterURL", t.posterUrl ?: JSONObject.NULL)
                    put("source", t.source)
                    put("magnet", t.magnet)
                    put("status", t.status.rawValue)
                    if (t.selectedFileId != null) put("selectedFileId", t.selectedFileId)
                    put("watchedEpisodes", JSONArray(t.watchedEpisodes.sorted()))
                    put("resumeSeconds", t.resumeSeconds)
                    if (t.lastWatchedFileId != null) put("lastWatchedFileId", t.lastWatchedFileId)
                    put("files", filesArr)
                    put("updatedAt", t.updatedAtMillis)
                }
            )
        }
        state.put("torrents", torrArr)

        root.put("state", state)
        return root.toString(2)
    }

    fun parseJsonBackup(raw: String): ImportedBackup? {
        return try {
            val root = JSONObject(raw)
            val state = root.optJSONObject("state") ?: root

            val settings = AppSettings(
                themeMode = AppThemeMode.fromRaw(state.optString("themeMode", "dark")),
                activeWorkspace = AppWorkspace.fromRaw(state.optString("activeWorkspace", "yummyanime")),
                sortOrder = LibrarySortOrder.fromRaw(state.optString("sortOrder", "updatedAt")),
                combineWorkspaces = state.optBoolean("combineWorkspaces", false),
                animationsEnabled = state.optBoolean("animationsEnabled", true),
                lightweightMode = state.optBoolean("lightweightMode", false),
                showTimecodesButton = state.optBoolean("showTimecodesButton", true),
                selectedIconId = state.optString("selectedIconId", "light_ice_flat").ifBlank { "light_ice_flat" },
                metadataProvider = MetadataProvider.fromRaw(state.optString("metadataProvider", "yummyanime")),
                torrServerUrl = state.optString("torrServerUrl", "http://127.0.0.1:8090").ifBlank { "http://127.0.0.1:8090" },
                jacRedUrl = state.optString("jacRedUrl", "https://jacred.xyz").ifBlank { "https://jacred.xyz" },
                ramCacheSizeMb = state.optInt("ramCacheSizeMB", 128).takeIf { it in listOf(64, 128, 256, 512) } ?: 128,
                playerMode = PlayerMode.fromRaw(state.optString("playerMode", "builtin")),
                adBlockEnabled = state.optBoolean("adBlockEnabled", true)
            )

            val profObj = state.optJSONObject("yummyProfile")
            val profile = profObj?.let {
                YummyProfile(
                    mode = YummyAuthMode.fromRaw(it.optString("mode", "none")),
                    userId = if (it.has("userId") && !it.isNull("userId")) it.optInt("userId") else null,
                    nickname = it.optString("nickname", ""),
                    avatarUrl = it.optString("avatarURL").takeIf { s -> s.isNotBlank() && s != "null" },
                    accessToken = it.optString("accessToken").takeIf { s -> s.isNotBlank() && s != "null" },
                    lastSyncAtMillis = System.currentTimeMillis()
                )
            }

            val yummyEntries = mutableListOf<YummyLibraryEntry>()
            val yummyArr = state.optJSONArray("yummyLibrary")
            if (yummyArr != null) {
                for (i in 0 until yummyArr.length()) {
                    val o = yummyArr.optJSONObject(i) ?: continue
                    val id = o.optInt("id", -1)
                    if (id <= 0) continue
                    yummyEntries += YummyLibraryEntry(
                        id = id,
                        title = o.optString("title", "Без названия"),
                        originalTitle = o.optString("originalTitle", ""),
                        posterUrl = o.optString("posterURL").takeIf { s -> s.isNotBlank() && s != "null" },
                        score = if (o.has("score") && !o.isNull("score")) o.optDouble("score") else null,
                        year = o.optString("year").takeIf { s -> s.isNotBlank() && s != "null" },
                        status = WatchStatus.fromRaw(o.optString("status", "watching")),
                        watchedEpisodes = o.optInt("watchedEpisodes", 0),
                        totalEpisodes = if (o.has("totalEpisodes") && !o.isNull("totalEpisodes")) o.optInt("totalEpisodes") else null,
                        updatedAtMillis = o.optLong("updatedAt", System.currentTimeMillis())
                    )
                }
            }

            val torrents = mutableListOf<TorrentRecord>()
            val torrArr = state.optJSONArray("torrents")
            if (torrArr != null) {
                for (i in 0 until torrArr.length()) {
                    val o = torrArr.optJSONObject(i) ?: continue
                    val hash = o.optString("hash").trim()
                    if (hash.isEmpty()) continue
                    val watched = mutableSetOf<Int>()
                    val wArr = o.optJSONArray("watchedEpisodes")
                    if (wArr != null) {
                        for (j in 0 until wArr.length()) watched += wArr.optInt(j)
                    }
                    val files = mutableListOf<TorrentFileStat>()
                    val fArr = o.optJSONArray("files")
                    if (fArr != null) {
                        for (j in 0 until fArr.length()) {
                            val f = fArr.optJSONObject(j) ?: continue
                            files += TorrentFileStat(
                                id = f.optInt("id", j),
                                path = f.optString("path", ""),
                                length = f.optLong("length", 0L),
                                durationSeconds = if (f.has("durationSeconds") && !f.isNull("durationSeconds")) {
                                    f.optDouble("durationSeconds")
                                } else null
                            )
                        }
                    }
                    torrents += TorrentRecord(
                        hash = hash,
                        title = o.optString("title", "Без названия"),
                        posterUrl = o.optString("posterURL").takeIf { s -> s.isNotBlank() && s != "null" },
                        source = o.optString("source", "TorrServer"),
                        magnet = o.optString("magnet", ""),
                        status = WatchStatus.fromRaw(o.optString("status", "watching")),
                        selectedFileId = if (o.has("selectedFileId") && !o.isNull("selectedFileId")) o.optInt("selectedFileId") else null,
                        watchedEpisodes = watched,
                        resumeSeconds = o.optInt("resumeSeconds", 0),
                        lastWatchedFileId = if (o.has("lastWatchedFileId") && !o.isNull("lastWatchedFileId")) o.optInt("lastWatchedFileId") else null,
                        files = files,
                        updatedAtMillis = o.optLong("updatedAt", System.currentTimeMillis())
                    )
                }
            }

            ImportedBackup(settings, profile, yummyEntries, torrents)
        } catch (_: Exception) {
            null
        }
    }

    fun buildMarkdownExport(
        yummyEntries: List<YummyLibraryEntry>,
        torrents: List<TorrentRecord>
    ): String {
        val dateStr = SimpleDateFormat("dd.MM.yyyy HH:mm", Locale.getDefault()).format(Date())
        return buildString {
            appendLine("# AnimeStream — История просмотра")
            appendLine("_Экспортировано: ${dateStr}_")
            appendLine()
            if (yummyEntries.isNotEmpty()) {
                appendLine("## YummyAnime (${yummyEntries.size})")
                WatchStatus.entries.forEach { status ->
                    val group = yummyEntries.filter { it.status == status }
                    if (group.isNotEmpty()) {
                        appendLine()
                        appendLine("### ${status.title}")
                        group.forEach { e ->
                            val ep = if (e.totalEpisodes != null && e.totalEpisodes > 0) {
                                "${e.watchedEpisodes}/${e.totalEpisodes}"
                            } else "${e.watchedEpisodes}"
                            val score = e.score?.let { String.format(Locale.US, " ★%.1f", it) }.orEmpty()
                            appendLine("- **${e.title}** — $ep сер.$score")
                        }
                    }
                }
                appendLine()
            }
            if (torrents.isNotEmpty()) {
                appendLine("## Торренты (${torrents.size})")
                WatchStatus.entries.forEach { status ->
                    val group = torrents.filter { it.status == status }
                    if (group.isNotEmpty()) {
                        appendLine()
                        appendLine("### ${status.title}")
                        group.forEach { t ->
                            val watchedCount = t.watchedEpisodes.size
                            val pos = if (t.resumeSeconds > 0) " · стоп ${formatDuration(t.resumeSeconds)}" else ""
                            appendLine("- **${t.title}** — $watchedCount сер.$pos")
                        }
                    }
                }
            }
        }
    }

    fun writeTextToUri(context: Context, uri: Uri, text: String): Boolean = try {
        context.contentResolver.openOutputStream(uri)?.use { out ->
            out.write(text.toByteArray(Charsets.UTF_8))
        } != null
    } catch (_: Exception) {
        false
    }

    fun readTextFromUri(context: Context, uri: Uri): String? = try {
        context.contentResolver.openInputStream(uri)?.use { input ->
            input.readBytes().toString(Charsets.UTF_8)
        }
    } catch (_: Exception) {
        null
    }
}
