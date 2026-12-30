package com.example.data.remote

import com.example.core.AppLogger
import com.example.data.model.AnimeCard
import com.example.data.model.MetadataProvider
import com.example.data.model.WatchStatus
import com.example.data.model.YummyLibraryEntry
import com.example.data.model.YummyVideoItem
import com.example.data.model.normalizePosterUrl
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import org.json.JSONArray
import org.json.JSONObject
import java.net.URLEncoder
import java.util.Locale

class MetadataClient(private val okHttp: OkHttpClient) {
    private val desktopUa = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15"
    private val jsonMedia = "application/json".toMediaType()

    suspend fun searchAnime(query: String, provider: MetadataProvider): List<AnimeCard> {
        val trimmed = query.trim()
        if (trimmed.isEmpty()) return emptyList()
        val primary = when (provider) {
            MetadataProvider.YUMMY_ANIME -> searchYummyAnime(trimmed)
            MetadataProvider.ANILIBERTY -> searchAniLiberty(trimmed)
            MetadataProvider.SHIKIMORI -> searchShikimori(trimmed)
        }
        if (primary.isNotEmpty()) return primary
        if (provider != MetadataProvider.YUMMY_ANIME) {
            AppLogger.info("Провайдер ${provider.title} вернул 0 для '$trimmed', фоллбэк на YummyAnime")
            return searchYummyAnime(trimmed)
        }
        return emptyList()
    }

    suspend fun searchYummyAnime(query: String, limit: Int = 10): List<AnimeCard> =
        withContext(Dispatchers.IO) {
            val url = "https://api.yani.tv/search".toHttpUrlOrNull()?.newBuilder()
                ?.addQueryParameter("q", query)
                ?.addQueryParameter("limit", limit.toString())
                ?.build() ?: return@withContext emptyList()
            val req = Request.Builder()
                .url(url)
                .header("User-Agent", desktopUa)
                .header("Accept", "application/json")
                .build()
            try {
                okHttp.newCall(req).execute().use { resp ->
                    if (!resp.isSuccessful) return@withContext emptyList()
                    val body = resp.body?.string().orEmpty()
                    val arr = JSONObject(body).optJSONArray("response") ?: return@withContext emptyList()
                    val result = mutableListOf<AnimeCard>()
                    for (i in 0 until arr.length()) {
                        val item = arr.optJSONObject(i) ?: continue
                        val animeId = item.optInt("anime_id", -1)
                        if (animeId <= 0) continue
                        val title = item.optString("title", "Без названия")
                        val poster = item.optJSONObject("poster")
                        val rawPoster = poster?.optString("fullsize").takeUnless { it.isNullOrBlank() }
                            ?: poster?.optString("big").takeUnless { it.isNullOrBlank() }
                            ?: poster?.optString("medium").takeUnless { it.isNullOrBlank() }
                        val ratingObj = item.optJSONObject("rating")
                        val avg = ratingObj?.optDouble("average", 0.0) ?: 0.0
                        val shiki = ratingObj?.optDouble("shikimori_rating", 0.0) ?: 0.0
                        val scoreStr = when {
                            avg > 0 -> String.format(Locale.US, "%.1f", avg)
                            shiki > 0 -> String.format(Locale.US, "%.1f", shiki)
                            else -> null
                        }
                        val year = item.optInt("year", 0).takeIf { it > 0 }?.toString()
                        val typeObj = item.optJSONObject("type")
                        val kind = typeObj?.optString("shortname").takeUnless { it.isNullOrBlank() }
                            ?: typeObj?.optString("name").takeUnless { it.isNullOrBlank() }
                        val status = item.optJSONObject("anime_status")?.optString("title")?.takeIf { it.isNotBlank() }
                        val alias = item.optJSONObject("remote_ids")?.optString("anilibria_alias")
                            ?.replace('-', ' ')
                            ?.replaceFirstChar { it.uppercase(Locale.getDefault()) }
                            ?: title
                        result += AnimeCard(
                            id = animeId,
                            yummyId = animeId,
                            name = alias,
                            russian = title,
                            posterUrl = normalizePosterUrl(rawPoster),
                            kind = kind,
                            score = scoreStr,
                            status = status,
                            episodes = null,
                            airedOn = year,
                            description = item.optString("description").takeIf { it.isNotBlank() },
                            sourceProvider = MetadataProvider.YUMMY_ANIME
                        )
                    }
                    AppLogger.info("YummyAnime '$query': ${result.size} карточек")
                    result
                }
            } catch (e: Exception) {
                AppLogger.warn("YummyAnime поиск '$query': ${e.message}")
                emptyList()
            }
        }

    suspend fun searchAniLiberty(query: String): List<AnimeCard> =
        withContext(Dispatchers.IO) {
            val url = "https://aniliberty.top/api/v1/app/search/releases".toHttpUrlOrNull()?.newBuilder()
                ?.addQueryParameter("query", query)
                ?.build() ?: return@withContext emptyList()
            val req = Request.Builder()
                .url(url)
                .header("User-Agent", desktopUa)
                .build()
            try {
                okHttp.newCall(req).execute().use { resp ->
                    if (!resp.isSuccessful) return@withContext emptyList()
                    val body = resp.body?.string().orEmpty()
                    val arr = JSONArray(body)
                    val out = mutableListOf<AnimeCard>()
                    val count = minOf(arr.length(), 10)
                    for (i in 0 until count) {
                        val rel = arr.optJSONObject(i) ?: continue
                        val id = rel.optInt("id", -1)
                        if (id <= 0) continue
                        val nameObj = rel.optJSONObject("name")
                        val ru = nameObj?.optString("main").takeUnless { it.isNullOrBlank() } ?: "Без названия"
                        val en = nameObj?.optString("english").takeUnless { it.isNullOrBlank() } ?: ru
                        val posterObj = rel.optJSONObject("poster")
                        val posterPath = posterObj?.optString("src").takeUnless { it.isNullOrBlank() }
                            ?: posterObj?.optString("preview").takeUnless { it.isNullOrBlank() }
                        val posterUrl = posterPath?.let { p ->
                            if (p.startsWith("http")) p else "https://aniliberty.top$p"
                        }
                        val score = rel.optJSONObject("rating")?.optDouble("average", 0.0)
                            ?.takeIf { it > 0 }?.let { String.format(Locale.US, "%.1f", it) }
                        val typeObj = rel.optJSONObject("type")
                        val kind = typeObj?.optString("description").takeUnless { it.isNullOrBlank() }
                            ?: typeObj?.optString("value").takeUnless { it.isNullOrBlank() }
                        val year = rel.optInt("year", 0).takeIf { it > 0 }?.toString()
                        val epTotal = rel.optInt("episodes_total", 0).takeIf { it > 0 }
                        out += AnimeCard(
                            id = id,
                            yummyId = null,
                            name = en,
                            russian = ru,
                            posterUrl = posterUrl,
                            kind = kind,
                            score = score,
                            status = if (rel.optBoolean("is_ongoing", false)) "онгоинг" else "вышел",
                            episodes = epTotal,
                            airedOn = year,
                            description = rel.optString("description").takeIf { it.isNotBlank() },
                            sourceProvider = MetadataProvider.ANILIBERTY
                        )
                    }
                    AppLogger.info("AniLiberty '$query': ${out.size} карточек")
                    out
                }
            } catch (e: Exception) {
                AppLogger.warn("AniLiberty поиск '$query': ${e.message}")
                emptyList()
            }
        }

    suspend fun searchShikimori(query: String): List<AnimeCard> =
        withContext(Dispatchers.IO) {
            val url = "https://shikimori.io/api/animes".toHttpUrlOrNull()?.newBuilder()
                ?.addQueryParameter("search", query)
                ?.addQueryParameter("limit", "8")
                ?.build() ?: return@withContext emptyList()
            val req = Request.Builder()
                .url(url)
                .header("User-Agent", "AnimeStream/1.1")
                .build()
            try {
                okHttp.newCall(req).execute().use { resp ->
                    if (!resp.isSuccessful) return@withContext emptyList()
                    val arr = JSONArray(resp.body?.string().orEmpty())
                    val out = mutableListOf<AnimeCard>()
                    for (i in 0 until arr.length()) {
                        val o = arr.optJSONObject(i) ?: continue
                        val imgObj = o.optJSONObject("image")
                        val rawImg = imgObj?.optString("original").takeUnless { it.isNullOrBlank() }
                            ?: imgObj?.optString("preview").takeUnless { it.isNullOrBlank() }
                        val poster = rawImg?.let { if (it.startsWith("http")) it else "https://shikimori.io$it" }
                        out += AnimeCard(
                            id = o.optInt("id", i),
                            yummyId = null,
                            name = o.optString("name", ""),
                            russian = o.optString("russian").takeIf { it.isNotBlank() },
                            posterUrl = normalizePosterUrl(poster),
                            kind = o.optString("kind").takeIf { it.isNotBlank() },
                            score = o.optString("score").takeIf { it.isNotBlank() && it != "0.0" },
                            status = o.optString("status").takeIf { it.isNotBlank() },
                            episodes = o.optInt("episodes", 0).takeIf { it > 0 },
                            airedOn = o.optString("aired_on").take(4).takeIf { it.isNotBlank() },
                            description = null,
                            sourceProvider = MetadataProvider.SHIKIMORI
                        )
                    }
                    AppLogger.info("Shikimori '$query': ${out.size} карточек")
                    out
                }
            } catch (e: Exception) {
                AppLogger.warn("Shikimori поиск '$query': ${e.message}")
                emptyList()
            }
        }

    suspend fun fetchYummyVideos(animeId: Int): List<YummyVideoItem> =
        withContext(Dispatchers.IO) {
            val req = Request.Builder()
                .url("https://api.yani.tv/anime/$animeId/videos")
                .header("User-Agent", desktopUa)
                .header("Accept", "application/json")
                .build()
            try {
                okHttp.newCall(req).execute().use { resp ->
                    if (!resp.isSuccessful) {
                        AppLogger.warn("YummyAnime видео id=$animeId: HTTP ${resp.code}")
                        return@withContext emptyList()
                    }
                    val arr = JSONObject(resp.body?.string().orEmpty()).optJSONArray("response")
                        ?: return@withContext emptyList()
                    val videos = mutableListOf<YummyVideoItem>()
                    for (i in 0 until arr.length()) {
                        val v = arr.optJSONObject(i) ?: continue
                        var rawUrl = v.optString("iframe_url").trim()
                        if (rawUrl.isEmpty() || rawUrl == "null") continue
                        if (rawUrl.startsWith("//")) rawUrl = "https:$rawUrl"
                        val data = v.optJSONObject("data")
                        val player = data?.optString("player").orEmpty()
                            .replace("Плеер ", "").trim().ifEmpty { "Плеер" }
                        val dub = data?.optString("dubbing").orEmpty()
                            .replace("Озвучка ", "").trim().ifEmpty { "Оригинал" }
                        val dur = v.optInt("duration", 0).takeIf { it > 0 }
                        videos += YummyVideoItem(
                            id = v.optInt("video_id", i),
                            player = player,
                            dubbing = dub,
                            episodeNumber = v.optString("number").takeIf { it.isNotBlank() && it != "null" } ?: "1",
                            iframeUrl = rawUrl,
                            duration = dur
                        )
                    }
                    AppLogger.info("YummyAnime видео id=$animeId: загружено ${videos.size} потоков")
                    videos
                }
            } catch (e: Exception) {
                AppLogger.warn("YummyAnime видео id=$animeId: ${e.message}")
                emptyList()
            }
        }

    suspend fun findYummyAnimeId(title: String): Int? =
        searchYummyAnime(title, limit = 3).firstOrNull()?.yummyId

    data class RemoteUser(val id: Int, val nickname: String, val avatarUrl: String?)

    suspend fun fetchYummyPublicProfile(identifier: String): Result<RemoteUser> =
        withContext(Dispatchers.IO) {
            runCatching {
                var cleaned = identifier.trim()
                if (cleaned.contains("/users/")) {
                    cleaned = cleaned.substringAfter("/users/").trim('/')
                }
                require(cleaned.isNotEmpty()) { "Введите ник или ID профиля" }
                val pathSegment = if (cleaned.all { it.isDigit() }) "id$cleaned"
                else URLEncoder.encode(cleaned, "UTF-8")
                val req = Request.Builder()
                    .url("https://api.yani.tv/users/$pathSegment")
                    .header("User-Agent", desktopUa)
                    .header("Accept", "application/json")
                    .build()
                okHttp.newCall(req).execute().use { resp ->
                    if (!resp.isSuccessful) {
                        error("Профиль «$cleaned» не найден (HTTP ${resp.code})")
                    }
                    val u = JSONObject(resp.body?.string().orEmpty()).getJSONObject("response")
                    val avatars = u.optJSONObject("avatars")
                    val rawAvatar = avatars?.optString("big").takeUnless { it.isNullOrBlank() }
                        ?: avatars?.optString("small").takeUnless { it.isNullOrBlank() }
                    RemoteUser(
                        id = u.getInt("id"),
                        nickname = u.optString("nickname").takeIf { it.isNotBlank() } ?: "id${u.getInt("id")}",
                        avatarUrl = normalizePosterUrl(rawAvatar)
                    )
                }
            }
        }

    suspend fun loginYummy(login: String, password: String): Result<String> =
        withContext(Dispatchers.IO) {
            runCatching {
                val payload = JSONObject().apply {
                    put("login", login.trim())
                    put("password", password)
                }
                val req = Request.Builder()
                    .url("https://api.yani.tv/profile/login")
                    .post(payload.toString().toRequestBody(jsonMedia))
                    .header("User-Agent", desktopUa)
                    .header("Accept", "application/json")
                    .build()
                okHttp.newCall(req).execute().use { resp ->
                    val raw = resp.body?.string().orEmpty()
                    val json = runCatching { JSONObject(raw) }.getOrNull()
                    val token = json?.optJSONObject("response")?.optString("token").orEmpty()
                    if (token.isNotBlank()) return@runCatching token
                    val errMsg = json?.optString("error").orEmpty()
                    error(errMsg.ifBlank { "Не удалось войти (HTTP ${resp.code}). Попробуйте вход по токену." })
                }
            }
        }

    suspend fun fetchYummyMyProfile(token: String): Result<RemoteUser> =
        withContext(Dispatchers.IO) {
            runCatching {
                val req = Request.Builder()
                    .url("https://api.yani.tv/profile")
                    .header("Authorization", "Bearer ${token.trim()}")
                    .header("User-Agent", desktopUa)
                    .header("Accept", "application/json")
                    .build()
                okHttp.newCall(req).execute().use { resp ->
                    if (!resp.isSuccessful) error("Неверный токен или ошибка доступа (HTTP ${resp.code})")
                    val u = JSONObject(resp.body?.string().orEmpty()).getJSONObject("response")
                    val avatars = u.optJSONObject("avatars")
                    val rawAvatar = avatars?.optString("big").takeUnless { it.isNullOrBlank() }
                        ?: avatars?.optString("small").takeUnless { it.isNullOrBlank() }
                    RemoteUser(
                        id = u.getInt("id"),
                        nickname = u.optString("nickname").takeIf { it.isNotBlank() } ?: "id${u.getInt("id")}",
                        avatarUrl = normalizePosterUrl(rawAvatar)
                    )
                }
            }
        }

    suspend fun fetchYummyLists(userId: Int?, token: String?): Result<List<YummyLibraryEntry>> =
        withContext(Dispatchers.IO) {
            runCatching {
                val url = if (!token.isNullOrBlank()) {
                    "https://api.yani.tv/profile/lists"
                } else {
                    require(userId != null) { "Не указан ID профиля" }
                    "https://api.yani.tv/users/$userId/lists"
                }
                val builder = Request.Builder()
                    .url(url)
                    .header("User-Agent", desktopUa)
                    .header("Accept", "application/json")
                if (!token.isNullOrBlank()) {
                    builder.header("Authorization", "Bearer ${token.trim()}")
                }
                okHttp.newCall(builder.build()).execute().use { resp ->
                    if (!resp.isSuccessful) error("Не удалось загрузить списки (HTTP ${resp.code})")
                    val arr = JSONObject(resp.body?.string().orEmpty()).optJSONArray("response") ?: JSONArray()
                    val now = System.currentTimeMillis()
                    val list = mutableListOf<YummyLibraryEntry>()
                    for (i in 0 until arr.length()) {
                        val item = arr.optJSONObject(i) ?: continue
                        val id = item.optInt("anime_id", -1)
                        if (id <= 0) continue
                        val poster = item.optJSONObject("poster")
                        val rawPoster = poster?.optString("fullsize").takeUnless { it.isNullOrBlank() }
                            ?: poster?.optString("big").takeUnless { it.isNullOrBlank() }
                            ?: poster?.optString("medium").takeUnless { it.isNullOrBlank() }
                        val listInner = item.optJSONObject("user")?.optJSONObject("list")?.optJSONObject("list")
                        val status = WatchStatus.fromYummyList(
                            id = listInner?.optInt("id", -1)?.takeIf { it > 0 },
                            href = listInner?.optString("href"),
                            title = listInner?.optString("title")
                        )
                        val score = item.optDouble("rating", 0.0).takeIf { it > 0 }
                        val year = item.optInt("year", 0).takeIf { it > 0 }?.toString()
                        val dateSec = item.optLong("date", 0L)
                        list += YummyLibraryEntry(
                            id = id,
                            title = item.optString("title", "Без названия"),
                            originalTitle = "",
                            posterUrl = normalizePosterUrl(rawPoster),
                            score = score,
                            year = year,
                            status = status,
                            watchedEpisodes = 0,
                            totalEpisodes = null,
                            updatedAtMillis = if (dateSec > 0) dateSec * 1000L else now
                        )
                    }
                    list
                }
            }
        }

    suspend fun pushYummyStatus(animeId: Int, status: WatchStatus, token: String) =
        withContext(Dispatchers.IO) {
            try {
                val payload = JSONObject().put("list_id", WatchStatus.toYummyListId(status))
                val req = Request.Builder()
                    .url("https://api.yani.tv/anime/$animeId/list")
                    .post(payload.toString().toRequestBody(jsonMedia))
                    .header("Authorization", "Bearer ${token.trim()}")
                    .header("User-Agent", desktopUa)
                    .header("Accept", "application/json")
                    .build()
                okHttp.newCall(req).execute().use { resp ->
                    AppLogger.info("YummyAnime push status id=$animeId -> ${status.rawValue} (HTTP ${resp.code})")
                }
            } catch (e: Exception) {
                AppLogger.warn("YummyAnime push status error: ${e.message}")
            }
        }
}
