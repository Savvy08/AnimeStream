package com.example.data.remote

import com.example.core.AppLogger
import com.example.data.model.SearchResult
import com.example.data.model.TorrentFileStat
import com.example.data.model.TorrentRecord
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.withContext
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.MultipartBody
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import org.json.JSONArray
import org.json.JSONObject
import java.net.URLEncoder
import java.nio.charset.Charset
import java.util.concurrent.TimeUnit

class TorrServerClient(baseClient: OkHttpClient) {
    private val normalClient = baseClient
    private val fastClient = baseClient.newBuilder()
        .connectTimeout(6, TimeUnit.SECONDS)
        .readTimeout(9, TimeUnit.SECONDS)
        .build()
    private val preloadClient = baseClient.newBuilder()
        .connectTimeout(8, TimeUnit.SECONDS)
        .readTimeout(15, TimeUnit.SECONDS)
        .build()

    private val jsonMedia = "application/json".toMediaType()
    private val cp1251: Charset = Charset.forName("windows-1251")
    private val desktopUa = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)"

    private val defaultTrackers = listOf(
        "http://tr.rutor.org:2710/announce",
        "http://tracker.opentrackr.org:1337/announce",
        "http://bt01.nnm-club.info:2710/announce",
        "http://bt02.nnm-club.info:2710/announce",
        "http://bt4.t-ru.org/ann?magnet",
        "http://t.nyaatracker.com/announce",
        "udp://tracker.opentrackr.org:1337/announce",
        "udp://opentor.org:2710",
        "udp://open.stealth.si:80/announce"
    )

    fun normalizeBaseUrl(raw: String): String {
        val trimmed = raw.trim().trimEnd('/')
        if (trimmed.isEmpty()) return "http://127.0.0.1:8090"
        return if (trimmed.startsWith("http://") || trimmed.startsWith("https://")) trimmed else "http://$trimmed"
    }

    fun enrichMagnet(raw: String): String {
        if (!raw.lowercase().startsWith("magnet:?")) return raw
        var result = raw
        for (tr in defaultTrackers) {
            val encoded = URLEncoder.encode(tr, "UTF-8")
            if (!result.contains(encoded) && !result.contains(tr)) {
                result += "&tr=$encoded"
            }
        }
        return result
    }

    suspend fun echo(baseUrl: String): String? = withContext(Dispatchers.IO) {
        val url = "${normalizeBaseUrl(baseUrl)}/echo"
        try {
            fastClient.newCall(Request.Builder().url(url).build()).execute().use { resp ->
                if (!resp.isSuccessful) return@withContext null
                resp.body?.string()?.trim()?.takeIf { it.isNotEmpty() }
            }
        } catch (_: Exception) {
            null
        }
    }

    suspend fun configureRamCache(baseUrl: String, cacheSizeMb: Int, lightweightMode: Boolean): Boolean =
        withContext(Dispatchers.IO) {
            try {
                val settingsUrl = "${normalizeBaseUrl(baseUrl)}/settings"
                val getReq = Request.Builder()
                    .url(settingsUrl)
                    .post("""{"action":"get"}""".toRequestBody(jsonMedia))
                    .build()
                val sets = normalClient.newCall(getReq).execute().use { resp ->
                    if (!resp.isSuccessful) return@withContext false
                    JSONObject(resp.body?.string().orEmpty())
                }
                sets.put("CacheSize", cacheSizeMb.toLong() * 1024L * 1024L)
                sets.put("UseDisk", false)
                sets.put("RemoveCacheOnDrop", true)
                sets.put("EnableRutorSearch", true)
                sets.put("PreloadCache", if (lightweightMode) 35 else 50)
                sets.put("ReaderReadAHead", if (lightweightMode) 80 else 95)
                sets.put("ConnectionsLimit", if (lightweightMode) 12 else 25)

                val payload = JSONObject().put("action", "set").put("sets", sets)
                val setReq = Request.Builder()
                    .url(settingsUrl)
                    .post(payload.toString().toRequestBody(jsonMedia))
                    .build()
                normalClient.newCall(setReq).execute().use { it.isSuccessful }
            } catch (e: Exception) {
                AppLogger.warn("TorrServer settings: ${e.message}")
                false
            }
        }

    suspend fun listTorrents(baseUrl: String): Result<List<TorrentRecord>> =
        withContext(Dispatchers.IO) {
            runCatching {
                val data = postJson(baseUrl, "torrents", JSONObject().put("action", "list"))
                val arr = JSONArray(data)
                (0 until arr.length()).mapNotNull { parseTorrentItem(arr.optJSONObject(it)) }
            }
        }

    suspend fun addTorrent(baseUrl: String, link: String, title: String = ""): Result<TorrentRecord> =
        withContext(Dispatchers.IO) {
            runCatching {
                val body = JSONObject()
                    .put("action", "add")
                    .put("link", enrichMagnet(link.trim()))
                    .put("title", title)
                    .put("save_to_db", true)
                val data = postJson(baseUrl, "torrents", body)
                parseTorrentItem(JSONObject(data)) ?: error("Пустой ответ от TorrServer")
            }
        }

    suspend fun uploadTorrentBytes(baseUrl: String, bytes: ByteArray, fileName: String): Result<TorrentRecord> =
        withContext(Dispatchers.IO) {
            runCatching {
                val body = MultipartBody.Builder()
                    .setType(MultipartBody.FORM)
                    .addFormDataPart("save", "true")
                    .addFormDataPart(
                        "file",
                        fileName,
                        bytes.toRequestBody("application/x-bittorrent".toMediaType())
                    )
                    .build()
                val req = Request.Builder()
                    .url("${normalizeBaseUrl(baseUrl)}/torrent/upload")
                    .post(body)
                    .build()
                normalClient.newCall(req).execute().use { resp ->
                    if (!resp.isSuccessful) error("Ошибка загрузки .torrent (HTTP ${resp.code})")
                    parseTorrentItem(JSONObject(resp.body?.string().orEmpty()))
                        ?: error("Не удалось разобрать ответ TorrServer")
                }
            }
        }

    suspend fun fetchStreamStat(baseUrl: String, hash: String): TorrentRecord? =
        withContext(Dispatchers.IO) {
            val url = "${normalizeBaseUrl(baseUrl)}/stream".toHttpUrlOrNull()?.newBuilder()
                ?.addQueryParameter("link", hash)
                ?.addQueryParameter("stat", "")
                ?.build() ?: return@withContext null
            try {
                fastClient.newCall(Request.Builder().url(url).build()).execute().use { resp ->
                    if (!resp.isSuccessful) return@withContext null
                    parseTorrentItem(JSONObject(resp.body?.string().orEmpty()))
                }
            } catch (_: Exception) {
                null
            }
        }

    suspend fun removeTorrent(baseUrl: String, hash: String): Boolean =
        withContext(Dispatchers.IO) {
            try {
                postJson(baseUrl, "torrents", JSONObject().put("action", "rem").put("hash", hash))
                true
            } catch (_: Exception) {
                false
            }
        }

    suspend fun dropTorrent(baseUrl: String, hash: String): Boolean =
        withContext(Dispatchers.IO) {
            try {
                postJson(baseUrl, "torrents", JSONObject().put("action", "drop").put("hash", hash))
                true
            } catch (_: Exception) {
                false
            }
        }

    fun streamUrl(baseUrl: String, hash: String, fileId: Int): String =
        "${normalizeBaseUrl(baseUrl)}/play/$hash/$fileId"

    suspend fun preload(baseUrl: String, hash: String, fileId: Int) =
        withContext(Dispatchers.IO) {
            val url = "${normalizeBaseUrl(baseUrl)}/stream".toHttpUrlOrNull()?.newBuilder()
                ?.addQueryParameter("link", hash)
                ?.addQueryParameter("index", fileId.toString())
                ?.addQueryParameter("preload", "")
                ?.build() ?: return@withContext
            AppLogger.info("Preload старт: hash=${hash.take(8)} fileId=$fileId")
            try {
                preloadClient.newCall(Request.Builder().url(url).build()).execute().use { resp ->
                    AppLogger.info("Preload ответ: HTTP ${resp.code}")
                }
            } catch (e: Exception) {
                AppLogger.warn("Preload ошибка: ${e.message}")
            }
        }

    suspend fun searchRutor(baseUrl: String, query: String): List<SearchResult> =
        withContext(Dispatchers.IO) {
            val url = "${normalizeBaseUrl(baseUrl)}/search/".toHttpUrlOrNull()?.newBuilder()
                ?.addQueryParameter("query", query)
                ?.build() ?: return@withContext emptyList()
            try {
                fastClient.newCall(Request.Builder().url(url).build()).execute().use { resp ->
                    if (!resp.isSuccessful) return@withContext emptyList()
                    val arr = JSONArray(resp.body?.string().orEmpty())
                    val out = mutableListOf<SearchResult>()
                    for (i in 0 until arr.length()) {
                        val o = arr.optJSONObject(i) ?: continue
                        val magnet = o.optString("magnet").trim()
                        if (magnet.isEmpty()) continue
                        val title = o.optString("title").takeIf { it.isNotBlank() }
                            ?: o.optString("name").takeIf { it.isNotBlank() }
                            ?: "Без названия"
                        out += SearchResult(
                            title = title,
                            magnet = magnet,
                            size = o.optString("size", ""),
                            seeders = o.optInt("seed", 0),
                            peers = o.optInt("peer", 0),
                            source = o.optString("tracker").ifBlank { "Rutor" }
                        )
                    }
                    AppLogger.info("Rutor '$query': ${out.size} раздач")
                    out
                }
            } catch (_: Exception) {
                emptyList()
            }
        }

    suspend fun searchNyaa(query: String): List<SearchResult> =
        withContext(Dispatchers.IO) {
            val url = "https://nyaa.si/".toHttpUrlOrNull()?.newBuilder()
                ?.addQueryParameter("page", "rss")
                ?.addQueryParameter("q", query)
                ?.addQueryParameter("c", "1_0")
                ?.build() ?: return@withContext emptyList()
            try {
                val req = Request.Builder().url(url).header("User-Agent", desktopUa).build()
                fastClient.newCall(req).execute().use { resp ->
                    if (!resp.isSuccessful) return@withContext emptyList()
                    val xml = resp.body?.string().orEmpty()
                    val itemRegex = Regex("""<item>(.*?)</item>""", RegexOption.DOT_MATCHES_ALL)
                    val out = mutableListOf<SearchResult>()
                    for (m in itemRegex.findAll(xml).take(12)) {
                        val block = m.groupValues[1]
                        val title = extractXmlTag("title", block) ?: continue
                        val hash = extractXmlTag("nyaa:infoHash", block) ?: continue
                        if (hash.isBlank()) continue
                        out += SearchResult(
                            title = title,
                            magnet = "magnet:?xt=urn:btih:$hash",
                            size = extractXmlTag("nyaa:size", block).orEmpty(),
                            seeders = extractXmlTag("nyaa:seeders", block)?.toIntOrNull() ?: 0,
                            peers = extractXmlTag("nyaa:leechers", block)?.toIntOrNull() ?: 0,
                            source = "Nyaa"
                        )
                    }
                    AppLogger.info("Nyaa '$query': ${out.size} раздач")
                    out
                }
            } catch (e: Exception) {
                AppLogger.warn("Nyaa '$query': ${e.message}")
                emptyList()
            }
        }

    suspend fun searchNNMClub(query: String): List<SearchResult> = coroutineScope {
        withContext(Dispatchers.IO) {
            val encoded = encodeCp1251(query)
            val urls = listOf(
                "https://nnmclub.to/forum/tracker.php?nm=$encoded",
                "https://nnmclub.to/forum/portal.php?q=$encoded"
            )
            var html = ""
            for (u in urls) {
                try {
                    val req = Request.Builder().url(u).header("User-Agent", desktopUa).build()
                    fastClient.newCall(req).execute().use { resp ->
                        if (resp.isSuccessful) {
                            val bytes = resp.body?.bytes() ?: return@use
                            val page = String(bytes, cp1251)
                            if (page.contains("viewtopic.php?t=")) {
                                html = page
                            }
                        }
                    }
                } catch (_: Exception) {
                    // try next endpoint
                }
                if (html.isNotEmpty()) break
            }
            if (html.isEmpty()) return@withContext emptyList()

            val linkRegex = Regex("""href="(viewtopic\.php\?t=\d+)"[^>]*>(.*?)</a>""", RegexOption.DOT_MATCHES_ALL)
            val queryWords = query.lowercase().split(Regex("""[^\p{L}\p{N}]+""")).filter { it.length >= 3 }
            val candidates = mutableListOf<Pair<String, String>>()
            val seen = mutableSetOf<String>()
            for (m in linkRegex.findAll(html)) {
                val href = m.groupValues[1]
                if (!seen.add(href)) continue
                val cleanTitle = m.groupValues[2].replace(Regex("<[^>]+>"), "").trim()
                if (cleanTitle.length <= 10) continue
                val lower = cleanTitle.lowercase()
                if (queryWords.isEmpty() || queryWords.any { lower.contains(it) }) {
                    candidates += href to cleanTitle
                    if (candidates.size >= 8) break
                }
            }

            val magnetRegex = Regex("""magnet:\?xt=urn:btih:[a-zA-Z0-9]+[^"'<\s]*""")
            val results = candidates.map { (href, title) ->
                async {
                    try {
                        val req = Request.Builder()
                            .url("https://nnmclub.to/forum/$href")
                            .header("User-Agent", desktopUa)
                            .build()
                        fastClient.newCall(req).execute().use { resp ->
                            if (!resp.isSuccessful) return@use null
                            val tHtml = String(resp.body?.bytes() ?: return@use null, cp1251)
                            val magnet = magnetRegex.find(tHtml)?.value
                                ?.replace("&amp;", "&") ?: return@use null
                            SearchResult(
                                title = title,
                                magnet = magnet,
                                source = "NNM-Club"
                            )
                        }
                    } catch (_: Exception) {
                        null
                    }
                }
            }.awaitAll().filterNotNull()
            AppLogger.info("NNM-Club '$query': ${results.size} раздач")
            results
        }
    }

    suspend fun searchJacRed(jacRedUrl: String, query: String): List<SearchResult> =
        withContext(Dispatchers.IO) {
            val trimmed = jacRedUrl.trim().trimEnd('/')
            if (trimmed.isEmpty()) return@withContext emptyList()
            val url = "$trimmed/api/v1.0/torrents".toHttpUrlOrNull()?.newBuilder()
                ?.addQueryParameter("search", query)
                ?.build() ?: return@withContext emptyList()
            try {
                fastClient.newCall(Request.Builder().url(url).build()).execute().use { resp ->
                    if (!resp.isSuccessful) return@withContext emptyList()
                    val arr = JSONArray(resp.body?.string().orEmpty())
                    val out = mutableListOf<SearchResult>()
                    for (i in 0 until minOf(arr.length(), 15)) {
                        val o = arr.optJSONObject(i) ?: continue
                        val magnet = o.optString("magnet").trim()
                        if (magnet.isEmpty()) continue
                        out += SearchResult(
                            title = o.optString("title").ifBlank { "Без названия" },
                            magnet = magnet,
                            size = o.optString("sizeName", ""),
                            seeders = o.optInt("sid", 0),
                            peers = o.optInt("pir", 0),
                            source = o.optString("tracker").ifBlank { "JacRed" }
                        )
                    }
                    AppLogger.info("JacRed '$query': ${out.size} раздач")
                    out
                }
            } catch (_: Exception) {
                emptyList()
            }
        }

    private fun extractXmlTag(tag: String, block: String): String? {
        val regex = Regex("<$tag>(.*?)</$tag>", RegexOption.DOT_MATCHES_ALL)
        val raw = regex.find(block)?.groupValues?.getOrNull(1) ?: return null
        return raw.replace("<![CDATA[", "")
            .replace("]]>", "")
            .replace("&amp;", "&")
            .replace("&lt;", "<")
            .replace("&gt;", ">")
            .trim()
            .takeIf { it.isNotEmpty() }
    }

    private fun encodeCp1251(text: String): String {
        val bytes = text.toByteArray(cp1251)
        val sb = StringBuilder()
        for (b in bytes) {
            val u = b.toInt() and 0xFF
            when {
                u in 48..57 || u in 65..90 || u in 97..122 || u == 45 || u == 95 || u == 46 -> sb.append(u.toChar())
                u == 32 -> sb.append('+')
                else -> sb.append(String.format("%%%02X", u))
            }
        }
        return sb.toString()
    }

    private fun postJson(baseUrl: String, path: String, body: JSONObject): String {
        val req = Request.Builder()
            .url("${normalizeBaseUrl(baseUrl)}/$path")
            .post(body.toString().toRequestBody(jsonMedia))
            .build()
        normalClient.newCall(req).execute().use { resp ->
            if (!resp.isSuccessful) error("HTTP ${resp.code}")
            return resp.body?.string().orEmpty()
        }
    }

    private fun parseTorrentItem(obj: JSONObject?): TorrentRecord? {
        if (obj == null) return null
        val hash = obj.optString("hash").trim()
        if (hash.isEmpty()) return null
        val title = obj.optString("title").takeIf { it.isNotBlank() }
            ?: obj.optString("name").takeIf { it.isNotBlank() }
            ?: hash.take(12)
        val files = mutableListOf<TorrentFileStat>()
        val statsArr = obj.optJSONArray("file_stats")
        if (statsArr != null) {
            for (i in 0 until statsArr.length()) {
                val f = statsArr.optJSONObject(i) ?: continue
                files += TorrentFileStat(
                    id = f.optInt("id", i + 1),
                    path = f.optString("path", ""),
                    length = f.optLong("length", 0L)
                )
            }
        }
        return TorrentRecord(
            hash = hash,
            title = title,
            posterUrl = obj.optString("poster").takeIf { it.isNotBlank() && it != "null" },
            source = "TorrServer",
            files = files,
            statPeers = obj.optInt("total_peers", obj.optInt("pending_peers", 0)),
            statSeeders = obj.optInt("connected_seeders", 0),
            statBytesLoaded = obj.optLong("bytes_read_useful_data", 0L),
            statTotalSize = obj.optLong("torrent_size", 0L)
        )
    }
}
