package com.example.data.model

import java.util.Locale

enum class AppWorkspace(val rawValue: String, val title: String) {
    YUMMY_ANIME("yummyanime", "YummyAnime"),
    TORRENTS("torrents", "Торренты");

    companion object {
        fun fromRaw(raw: String?): AppWorkspace = entries.firstOrNull { it.rawValue == raw } ?: YUMMY_ANIME
    }
}

enum class LibrarySortOrder(val rawValue: String, val title: String) {
    UPDATED_AT("updatedAt", "По обновлению"),
    TITLE("title", "По названию"),
    RATING("rating", "По рейтингу"),
    PROGRESS("progress", "По прогрессу");

    companion object {
        fun fromRaw(raw: String?): LibrarySortOrder = entries.firstOrNull { it.rawValue == raw } ?: UPDATED_AT
    }
}

enum class YummyAuthMode(val rawValue: String) {
    NONE("none"),
    PUBLIC_PROFILE("publicProfile"),
    TOKEN("token");

    companion object {
        fun fromRaw(raw: String?): YummyAuthMode = entries.firstOrNull { it.rawValue == raw } ?: NONE
    }
}

enum class MetadataProvider(val rawValue: String, val title: String, val subtitle: String) {
    YUMMY_ANIME("yummyanime", "YummyAnime", "Каталог обложек, поиск и онлайн-плеер"),
    ANILIBERTY("aniliberty", "AniLiberty", "Каталог и обложки релизов AniLibria"),
    SHIKIMORI("shikimori", "Shikimori", "Запасной каталог обложек");

    companion object {
        fun fromRaw(raw: String?): MetadataProvider = entries.firstOrNull { it.rawValue == raw } ?: YUMMY_ANIME
    }
}

enum class AppThemeMode(val rawValue: String, val title: String) {
    SYSTEM("system", "Авто"),
    LIGHT("light", "Светлая"),
    DARK("dark", "Тёмная");

    companion object {
        fun fromRaw(raw: String?): AppThemeMode = entries.firstOrNull { it.rawValue == raw } ?: DARK
    }
}

enum class SettingsTab(val title: String) {
    APPEARANCE("Оформление"),
    SYSTEM("Система"),
    DATA("Данные"),
    LOGS("Логи")
}

enum class WatchStatus(val rawValue: String, val title: String) {
    WATCHING("watching", "Смотрю"),
    COMPLETED("completed", "Просмотрено"),
    PLANNED("planned", "Планы"),
    ON_HOLD("onHold", "Отложено");

    companion object {
        fun fromRaw(raw: String?): WatchStatus = entries.firstOrNull { it.rawValue == raw } ?: WATCHING

        fun fromYummyList(id: Int?, href: String?, title: String?): WatchStatus {
            val h = href?.lowercase(Locale.ROOT).orEmpty()
            val t = title?.lowercase(Locale.ROOT).orEmpty()
            return when {
                id == 1 || h.contains("watching") || t.contains("смотр") -> WATCHING
                id == 2 || h.contains("plan") || t.contains("план") -> PLANNED
                id == 3 || h.contains("completed") || t.contains("просмотр") -> COMPLETED
                id == 4 || h.contains("hold") || t.contains("отлож") -> ON_HOLD
                else -> WATCHING
            }
        }

        fun toYummyListId(status: WatchStatus): Int = when (status) {
            WATCHING -> 1
            PLANNED -> 2
            COMPLETED -> 3
            ON_HOLD -> 4
        }
    }
}

enum class LibraryTab(val title: String, val status: WatchStatus?) {
    ALL("Все", null),
    WATCHING("Смотрю", WatchStatus.WATCHING),
    COMPLETED("Просмотрено", WatchStatus.COMPLETED),
    PLANNED("Планы", WatchStatus.PLANNED),
    ON_HOLD("Отложено", WatchStatus.ON_HOLD)
}

enum class PlayerMode(val rawValue: String, val title: String) {
    BUILTIN("builtin", "Встроенный Media3"),
    EXTERNAL("external", "Внешний плеер");

    companion object {
        fun fromRaw(raw: String?): PlayerMode = entries.firstOrNull { it.rawValue == raw } ?: BUILTIN
    }
}

data class YummyProfile(
    val mode: YummyAuthMode = YummyAuthMode.NONE,
    val userId: Int? = null,
    val nickname: String = "",
    val avatarUrl: String? = null,
    val accessToken: String? = null,
    val lastSyncAtMillis: Long? = null
) {
    val isConnected: Boolean
        get() = mode != YummyAuthMode.NONE && (nickname.isNotBlank() || userId != null)
}

data class YummyLibraryEntry(
    val id: Int,
    val title: String,
    val originalTitle: String = "",
    val posterUrl: String? = null,
    val score: Double? = null,
    val year: String? = null,
    val status: WatchStatus = WatchStatus.WATCHING,
    val watchedEpisodes: Int = 0,
    val totalEpisodes: Int? = null,
    val updatedAtMillis: Long = System.currentTimeMillis()
)

data class YummyVideoItem(
    val id: Int,
    val player: String,
    val dubbing: String,
    val episodeNumber: String,
    val iframeUrl: String,
    val duration: Int? = null
) {
    val episodeSortKey: Double
        get() = episodeNumber.replace(',', '.').toDoubleOrNull() ?: 99999.0
}

data class TorrentFileStat(
    val id: Int,
    val path: String,
    val length: Long,
    val durationSeconds: Double? = null
) {
    val fileName: String
        get() = path.substringAfterLast('/').substringAfterLast('\\')

    val isVideo: Boolean
        get() {
            val ext = fileName.substringAfterLast('.', "").lowercase(Locale.ROOT)
            return ext in setOf("mkv", "mp4", "avi", "mov", "webm", "m4v", "ts", "m2ts")
        }

    val formattedSize: String
        get() = formatBytes(length)

    // Exact regex port from Savvy08/AnimeStream Models.swift
    val episodeRange: Pair<Int, Int>?
        get() {
            val cleanName = fileName.replace(NOISE_REGEX, " ")
            RANGE_REGEX.find(cleanName)?.let { match ->
                val start = match.groupValues[1].toIntOrNull()
                val end = match.groupValues[2].toIntOrNull()
                if (start != null && end != null && start < end && end < 1900) {
                    return start to end
                }
            }
            for (regex in SINGLE_EPISODE_REGEXES) {
                val match = regex.find(cleanName) ?: continue
                val num = match.groupValues[1].toIntOrNull()
                if (num != null && num < 1900) {
                    return num to num
                }
            }
            return null
        }

    val isMergedPack: Boolean
        get() {
            val range = episodeRange ?: return false
            return range.second > range.first
        }

    val episodeLabel: String?
        get() {
            val (a, b) = episodeRange ?: return null
            return if (a == b) "Серия $a" else "Серии $a-$b"
        }

    val shortBadge: String
        get() {
            val (a, b) = episodeRange ?: return "#$id"
            return if (a == b) "$a" else "$a-$b"
        }

    companion object {
        private val NOISE_REGEX = Regex(
            """(?i)\b(?:dv\d+(?:\.\d+)?|h\.?26[45]|x26[45]|av1|2160p|1080p|720p|4k|10-?bit|hdr\d*)\b"""
        )
        private val RANGE_REGEX = Regex(
            """(?:^|[\s\[\(\-_])(\d{1,4})\s*[-–]\s*(\d{1,4})(?:$|[\s\]\)\-_.])"""
        )
        private val SINGLE_EPISODE_REGEXES = listOf(
            Regex("""(?i)(?:s\d{1,2}e|ep?\.?\s*|серия\s*|episode\s*)(\d{1,4})"""),
            Regex("""(?:^|[\s\[\(\-_])(\d{1,4})(?:v\d)?(?:[\s\]\)\-_.]|$)""")
        )
    }
}

data class TorrentRecord(
    val hash: String,
    val title: String,
    val posterUrl: String? = null,
    val source: String = "TorrServer",
    val magnet: String = "",
    val status: WatchStatus = WatchStatus.WATCHING,
    val selectedFileId: Int? = null,
    val watchedEpisodes: Set<Int> = emptySet(),
    val resumeSeconds: Int = 0,
    val lastWatchedFileId: Int? = null,
    val files: List<TorrentFileStat> = emptyList(),
    val updatedAtMillis: Long = System.currentTimeMillis(),
    val statPeers: Int = 0,
    val statSeeders: Int = 0,
    val statBytesLoaded: Long = 0,
    val statTotalSize: Long = 0
) {
    val videoFiles: List<TorrentFileStat>
        get() = files.filter { it.isVideo }.sortedWith(
            compareBy<TorrentFileStat> { it.episodeRange?.first ?: Int.MAX_VALUE }
                .thenBy { it.fileName.lowercase(Locale.ROOT) }
        )

    val totalEpisodesEstimate: Int
        get() {
            var maxEp = 0
            videoFiles.forEach { file ->
                val range = file.episodeRange
                if (range != null && range.second > maxEp) maxEp = range.second
            }
            return if (maxEp > 0) maxEp else videoFiles.size
        }
}

data class SearchResult(
    val title: String,
    val magnet: String,
    val size: String = "",
    val seeders: Int = 0,
    val peers: Int = 0,
    val source: String = ""
)

data class AnimeCard(
    val id: Int,
    val yummyId: Int? = null,
    val name: String,
    val russian: String? = null,
    val posterUrl: String? = null,
    val kind: String? = null,
    val score: String? = null,
    val status: String? = null,
    val episodes: Int? = null,
    val airedOn: String? = null,
    val description: String? = null,
    val sourceProvider: MetadataProvider = MetadataProvider.YUMMY_ANIME
) {
    val displayTitle: String
        get() = if (!russian.isNullOrBlank()) russian else name
}

data class AppSettings(
    val themeMode: AppThemeMode = AppThemeMode.DARK,
    val activeWorkspace: AppWorkspace = AppWorkspace.YUMMY_ANIME,
    val sortOrder: LibrarySortOrder = LibrarySortOrder.UPDATED_AT,
    val combineWorkspaces: Boolean = false,
    val animationsEnabled: Boolean = true,
    val lightweightMode: Boolean = false,
    val showTimecodesButton: Boolean = true,
    val selectedIconId: String = "light_ice_flat",
    val metadataProvider: MetadataProvider = MetadataProvider.YUMMY_ANIME,
    val torrServerUrl: String = "http://127.0.0.1:8090",
    val jacRedUrl: String = "https://jacred.xyz",
    val ramCacheSizeMb: Int = 128,
    val playerMode: PlayerMode = PlayerMode.BUILTIN,
    val adBlockEnabled: Boolean = true
)

fun formatBytes(bytes: Long): String {
    if (bytes <= 0L) return "0 Б"
    val kb = 1024.0
    val mb = kb * 1024.0
    val gb = mb * 1024.0
    return when {
        bytes >= gb -> String.format(Locale.getDefault(), "%.2f ГБ", bytes / gb)
        bytes >= mb -> String.format(Locale.getDefault(), "%.1f МБ", bytes / mb)
        bytes >= kb -> String.format(Locale.getDefault(), "%.0f КБ", bytes / kb)
        else -> "$bytes Б"
    }
}

fun formatDuration(seconds: Int): String {
    val safe = seconds.coerceAtLeast(0)
    val h = safe / 3600
    val m = (safe % 3600) / 60
    val s = safe % 60
    return if (h > 0) {
        String.format(Locale.getDefault(), "%d:%02d:%02d", h, m, s)
    } else {
        String.format(Locale.getDefault(), "%d:%02d", m, s)
    }
}

fun normalizePosterUrl(raw: String?): String? {
    if (raw.isNullOrBlank()) return null
    var str = raw.trim()
    if (str.startsWith("//")) str = "https:$str"
    str = str
        .replace("https://shikimori.one/", "https://shikimori.io/")
        .replace("http://shikimori.one/", "https://shikimori.io/")
    if (!str.startsWith("http://") && !str.startsWith("https://")) {
        str = if (str.startsWith("/")) "https://static.yani.tv$str" else "https://static.yani.tv/$str"
    }
    return str
}
