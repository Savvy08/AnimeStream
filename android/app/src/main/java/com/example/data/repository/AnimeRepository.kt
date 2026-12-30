package com.example.data.repository

import com.example.core.AppLogger
import com.example.data.local.AppDatabase
import com.example.data.local.ImportedBackup
import com.example.data.local.SettingsStore
import com.example.data.local.YummyEntryEntity
import com.example.data.model.AnimeCard
import com.example.data.model.AppSettings
import com.example.data.model.MetadataProvider
import com.example.data.model.SearchResult
import com.example.data.model.TorrentRecord
import com.example.data.model.WatchStatus
import com.example.data.model.YummyAuthMode
import com.example.data.model.YummyLibraryEntry
import com.example.data.model.YummyProfile
import com.example.data.model.YummyVideoItem
import com.example.data.remote.MetadataClient
import com.example.data.remote.TorrServerClient
import kotlinx.coroutines.flow.Flow

class AnimeRepository(
    private val db: AppDatabase,
    private val settingsStore: SettingsStore,
    private val metadataClient: MetadataClient,
    private val torrServerClient: TorrServerClient
) {
    val settings: Flow<AppSettings> = settingsStore.settingsFlow
    val profile: Flow<YummyProfile> = settingsStore.profileFlow
    val yummyEntries: Flow<List<YummyLibraryEntry>> = db.observeYummyEntries()
    val torrents: Flow<List<TorrentRecord>> = db.observeTorrents()

    suspend fun updateSettings(transform: (AppSettings) -> AppSettings) =
        settingsStore.updateSettings(transform)

    suspend fun saveYummyEntry(entry: YummyLibraryEntry) =
        db.yummyEntryDao().upsert(YummyEntryEntity.fromModel(entry))

    suspend fun deleteYummyEntry(id: Int) = db.yummyEntryDao().deleteById(id)

    suspend fun saveTorrent(record: TorrentRecord) = db.torrentDao().saveTorrentRecord(record)

    suspend fun deleteTorrent(hash: String, removeFromServer: Boolean, torrServerUrl: String) {
        db.torrentDao().deleteFullTorrent(hash)
        if (removeFromServer) {
            torrServerClient.removeTorrent(torrServerUrl, hash)
        }
    }

    suspend fun searchAnime(query: String, provider: MetadataProvider): List<AnimeCard> =
        metadataClient.searchAnime(query, provider)

    suspend fun fetchYummyVideos(animeId: Int): List<YummyVideoItem> =
        metadataClient.fetchYummyVideos(animeId)

    suspend fun findYummyAnimeId(title: String): Int? =
        metadataClient.findYummyAnimeId(title)

    suspend fun connectPublicProfile(identifier: String): Result<YummyProfile> {
        val userRes = metadataClient.fetchYummyPublicProfile(identifier)
        return userRes.mapCatching { user ->
            val profile = YummyProfile(
                mode = YummyAuthMode.PUBLIC_PROFILE,
                userId = user.id,
                nickname = user.nickname,
                avatarUrl = user.avatarUrl,
                accessToken = null,
                lastSyncAtMillis = System.currentTimeMillis()
            )
            settingsStore.saveProfile(profile)
            syncYummyLists(profile)
            profile
        }
    }

    suspend fun connectByToken(token: String): Result<YummyProfile> {
        val clean = token.trim()
        val userRes = metadataClient.fetchYummyMyProfile(clean)
        return userRes.mapCatching { user ->
            val profile = YummyProfile(
                mode = YummyAuthMode.TOKEN,
                userId = user.id,
                nickname = user.nickname,
                avatarUrl = user.avatarUrl,
                accessToken = clean,
                lastSyncAtMillis = System.currentTimeMillis()
            )
            settingsStore.saveProfile(profile)
            syncYummyLists(profile)
            profile
        }
    }

    suspend fun loginYummy(login: String, password: String): Result<YummyProfile> {
        val tokenRes = metadataClient.loginYummy(login, password)
        return tokenRes.fold(
            onSuccess = { token -> connectByToken(token) },
            onFailure = { Result.failure(it) }
        )
    }

    suspend fun disconnectProfile() {
        settingsStore.clearProfile()
        AppLogger.info("Профиль YummyAnime отключён")
    }

    suspend fun syncYummyLists(profile: YummyProfile): Result<Int> {
        val res = metadataClient.fetchYummyLists(profile.userId, profile.accessToken)
        return res.map { entries ->
            if (entries.isNotEmpty()) {
                db.yummyEntryDao().upsertAll(entries.map { YummyEntryEntity.fromModel(it) })
            }
            settingsStore.saveProfile(profile.copy(lastSyncAtMillis = System.currentTimeMillis()))
            AppLogger.info("Синхронизировано списков YummyAnime: ${entries.size}")
            entries.size
        }
    }

    suspend fun pushYummyStatusIfConnected(animeId: Int, status: WatchStatus, profile: YummyProfile) {
        if (profile.mode == YummyAuthMode.TOKEN && !profile.accessToken.isNullOrBlank()) {
            metadataClient.pushYummyStatus(animeId, status, profile.accessToken)
        }
    }

    suspend fun checkTorrServer(url: String): String? = torrServerClient.echo(url)

    suspend fun configureTorrServerCache(url: String, cacheMb: Int, lightweight: Boolean): Boolean =
        torrServerClient.configureRamCache(url, cacheMb, lightweight)

    suspend fun searchRutor(url: String, query: String): List<SearchResult> =
        torrServerClient.searchRutor(url, query)

    suspend fun searchNyaa(query: String): List<SearchResult> =
        torrServerClient.searchNyaa(query)

    suspend fun searchNNMClub(query: String): List<SearchResult> =
        torrServerClient.searchNNMClub(query)

    suspend fun searchJacRed(jacRedUrl: String, query: String): List<SearchResult> =
        torrServerClient.searchJacRed(jacRedUrl, query)

    suspend fun addTorrentMagnet(
        baseUrl: String,
        magnet: String,
        title: String,
        posterUrl: String?,
        source: String
    ): Result<TorrentRecord> {
        val res = torrServerClient.addTorrent(baseUrl, magnet, title)
        return res.map { added ->
            val record = added.copy(
                title = title.ifBlank { added.title },
                posterUrl = posterUrl ?: added.posterUrl,
                source = source,
                magnet = torrServerClient.enrichMagnet(magnet),
                updatedAtMillis = System.currentTimeMillis()
            )
            db.torrentDao().saveTorrentRecord(record)
            record
        }
    }

    suspend fun uploadTorrentFile(
        baseUrl: String,
        bytes: ByteArray,
        fileName: String
    ): Result<TorrentRecord> {
        val res = torrServerClient.uploadTorrentBytes(baseUrl, bytes, fileName)
        return res.map { added ->
            val record = added.copy(updatedAtMillis = System.currentTimeMillis())
            db.torrentDao().saveTorrentRecord(record)
            record
        }
    }

    suspend fun refreshTorrentStat(baseUrl: String, existing: TorrentRecord): TorrentRecord? {
        val remote = torrServerClient.fetchStreamStat(baseUrl, existing.hash) ?: return null
        val merged = existing.copy(
            title = if (existing.title.isNotBlank()) existing.title else remote.title,
            files = if (remote.files.isNotEmpty()) remote.files else existing.files,
            statPeers = remote.statPeers,
            statSeeders = remote.statSeeders,
            statBytesLoaded = remote.statBytesLoaded,
            statTotalSize = remote.statTotalSize,
            updatedAtMillis = System.currentTimeMillis()
        )
        db.torrentDao().saveTorrentRecord(merged)
        return merged
    }

    suspend fun syncServerTorrents(baseUrl: String): Result<Int> {
        val res = torrServerClient.listTorrents(baseUrl)
        return res.map { list ->
            list.forEach { remote ->
                db.torrentDao().saveTorrentRecord(remote)
            }
            list.size
        }
    }

    suspend fun preloadFile(baseUrl: String, hash: String, fileId: Int) =
        torrServerClient.preload(baseUrl, hash, fileId)

    suspend fun dropTorrentCache(baseUrl: String, hash: String) =
        torrServerClient.dropTorrent(baseUrl, hash)

    fun streamUrl(baseUrl: String, hash: String, fileId: Int): String =
        torrServerClient.streamUrl(baseUrl, hash, fileId)

    suspend fun restoreBackup(backup: ImportedBackup) {
        if (backup.settings != null) {
            settingsStore.updateSettings { backup.settings }
        }
        if (backup.profile != null) {
            settingsStore.saveProfile(backup.profile)
        }
        if (backup.yummyEntries.isNotEmpty()) {
            db.yummyEntryDao().clearAll()
            db.yummyEntryDao().upsertAll(backup.yummyEntries.map { YummyEntryEntity.fromModel(it) })
        }
        if (backup.torrents.isNotEmpty()) {
            db.torrentDao().replaceAll(backup.torrents)
        }
        AppLogger.info(
            "Бэкап восстановлен: ${backup.yummyEntries.size} YummyAnime, ${backup.torrents.size} торрентов"
        )
    }
}
