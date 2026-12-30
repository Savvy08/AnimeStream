package com.example.ui

import android.content.Context
import android.net.Uri
import androidx.lifecycle.ViewModel
import androidx.lifecycle.ViewModelProvider
import androidx.lifecycle.viewModelScope
import coil.annotation.ExperimentalCoilApi
import coil.imageLoader
import com.example.AnimeStreamApplication
import com.example.BuildConfig
import com.example.core.AppIconManager
import com.example.core.AppLogger
import com.example.core.AppUpdater
import com.example.core.TorrServerService
import com.example.core.UpdateInfo
import com.example.core.UpdateInstallResult
import kotlinx.coroutines.delay
import com.example.data.local.BackupManager
import com.example.data.model.AnimeCard
import com.example.data.model.AppSettings
import com.example.data.model.AppThemeMode
import com.example.data.model.AppWorkspace
import com.example.data.model.LibrarySortOrder
import com.example.data.model.LibraryTab
import com.example.data.model.MetadataProvider
import com.example.data.model.PlayerMode
import com.example.data.model.SearchResult
import com.example.data.model.SettingsTab
import com.example.data.model.TorrentFileStat
import com.example.data.model.TorrentRecord
import com.example.data.model.WatchStatus
import com.example.data.model.YummyLibraryEntry
import com.example.data.model.YummyProfile
import com.example.data.model.YummyVideoItem
import com.example.data.model.formatBytes
import com.example.data.repository.AnimeRepository
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asSharedFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

sealed interface AppScreen {
    data object Home : AppScreen
    data object Search : AppScreen
    data object Settings : AppScreen
    data class TorrentDetail(val hash: String) : AppScreen
    data class OnlinePlayer(val animeId: Int, val title: String) : AppScreen
    data class MediaPlayer(
        val torrentHash: String,
        val title: String,
        val streamUrl: String,
        val fileId: Int,
        val episodeRangeStart: Int?,
        val episodeRangeEnd: Int?,
        val episodeLabel: String?,
        val startSeconds: Int
    ) : AppScreen
}

data class SearchUiState(
    val query: String = "",
    val isSearching: Boolean = false,
    val animeCards: List<AnimeCard> = emptyList(),
    val torrentResults: List<SearchResult> = emptyList(),
    val magnetInput: String = "",
    val error: String? = null
)

data class UpdateUiState(
    val currentVersion: String = BuildConfig.VERSION_NAME,
    val isChecking: Boolean = false,
    val isDownloading: Boolean = false,
    val progress: Float = 0f,
    val available: UpdateInfo? = null,
    val message: String? = null
)

class MainViewModel(private val repo: AnimeRepository) : ViewModel() {
    val settings: StateFlow<AppSettings> = repo.settings
        .stateIn(viewModelScope, SharingStarted.Eagerly, AppSettings())

    val profile: StateFlow<YummyProfile> = repo.profile
        .stateIn(viewModelScope, SharingStarted.Eagerly, YummyProfile())

    val yummyEntries: StateFlow<List<YummyLibraryEntry>> = repo.yummyEntries
        .stateIn(viewModelScope, SharingStarted.Eagerly, emptyList())

    val torrents: StateFlow<List<TorrentRecord>> = repo.torrents
        .stateIn(viewModelScope, SharingStarted.Eagerly, emptyList())

    private val _screenStack = MutableStateFlow<List<AppScreen>>(listOf(AppScreen.Home))
    val currentScreen: StateFlow<AppScreen> = MutableStateFlow<AppScreen>(AppScreen.Home).also { flow ->
        viewModelScope.launch {
            _screenStack.collect { stack -> flow.value = stack.lastOrNull() ?: AppScreen.Home }
        }
    }

    private val _libraryTab = MutableStateFlow(LibraryTab.ALL)
    val libraryTab: StateFlow<LibraryTab> = _libraryTab.asStateFlow()

    private val _settingsTab = MutableStateFlow(SettingsTab.APPEARANCE)
    val settingsTab: StateFlow<SettingsTab> = _settingsTab.asStateFlow()

    private val _searchState = MutableStateFlow(SearchUiState())
    val searchState: StateFlow<SearchUiState> = _searchState.asStateFlow()

    private val _torrServerStatus = MutableStateFlow<String?>(null)
    val torrServerStatus: StateFlow<String?> = _torrServerStatus.asStateFlow()

    private val _isCheckingServer = MutableStateFlow(false)
    val isCheckingServer: StateFlow<Boolean> = _isCheckingServer.asStateFlow()

    val embeddedServerRunning: StateFlow<Boolean> = TorrServerService.isRunning

    private val _updateState = MutableStateFlow(UpdateUiState())
    val updateState: StateFlow<UpdateUiState> = _updateState.asStateFlow()

    private val _onlineVideos = MutableStateFlow<List<YummyVideoItem>>(emptyList())
    val onlineVideos: StateFlow<List<YummyVideoItem>> = _onlineVideos.asStateFlow()

    private val _isLoadingVideos = MutableStateFlow(false)
    val isLoadingVideos: StateFlow<Boolean> = _isLoadingVideos.asStateFlow()

    private val _isSyncingProfile = MutableStateFlow(false)
    val isSyncingProfile: StateFlow<Boolean> = _isSyncingProfile.asStateFlow()

    private val _profileError = MutableStateFlow<String?>(null)
    val profileError: StateFlow<String?> = _profileError.asStateFlow()

    private val _showProfileDialog = MutableStateFlow(false)
    val showProfileDialog: StateFlow<Boolean> = _showProfileDialog.asStateFlow()

    private val _selectedAnimeCard = MutableStateFlow<AnimeCard?>(null)
    val selectedAnimeCard: StateFlow<AnimeCard?> = _selectedAnimeCard.asStateFlow()

    private val _cacheSizeText = MutableStateFlow("0 Б")
    val cacheSizeText: StateFlow<String> = _cacheSizeText.asStateFlow()

    private val _messages = MutableSharedFlow<String>(extraBufferCapacity = 8)
    val messages = _messages.asSharedFlow()

    private var searchJob: Job? = null

    init {
        checkTorrServerStatus(silent = true)
    }

    fun navigateTo(screen: AppScreen) {
        val current = _screenStack.value
        if (current.lastOrNull() == screen) return
        if (screen == AppScreen.Home) {
            _screenStack.value = listOf(AppScreen.Home)
        } else {
            _screenStack.value = current + screen
        }
    }

    fun switchTopLevel(screen: AppScreen) {
        _screenStack.value = if (screen == AppScreen.Home) {
            listOf(AppScreen.Home)
        } else {
            listOf(AppScreen.Home, screen)
        }
    }

    fun navigateBack(): Boolean {
        val stack = _screenStack.value
        if (stack.size <= 1) return false
        _screenStack.value = stack.dropLast(1)
        return true
    }

    fun setWorkspace(workspace: AppWorkspace) = viewModelScope.launch {
        repo.updateSettings { it.copy(activeWorkspace = workspace) }
    }

    fun setLibraryTab(tab: LibraryTab) {
        _libraryTab.value = tab
    }

    fun setSettingsTab(tab: SettingsTab) {
        _settingsTab.value = tab
    }

    fun setSortOrder(order: LibrarySortOrder) = viewModelScope.launch {
        repo.updateSettings { it.copy(sortOrder = order) }
    }

    fun setThemeMode(mode: AppThemeMode) = viewModelScope.launch {
        repo.updateSettings { it.copy(themeMode = mode) }
    }

    fun setCombineWorkspaces(combine: Boolean) = viewModelScope.launch {
        repo.updateSettings { it.copy(combineWorkspaces = combine) }
    }

    fun setAnimationsEnabled(enabled: Boolean) = viewModelScope.launch {
        repo.updateSettings { it.copy(animationsEnabled = enabled) }
    }

    fun setLightweightMode(enabled: Boolean) = viewModelScope.launch {
        repo.updateSettings { it.copy(lightweightMode = enabled) }
        val s = settings.value
        if (_torrServerStatus.value != null) {
            repo.configureTorrServerCache(s.torrServerUrl, s.ramCacheSizeMb, enabled)
        }
    }

    fun setShowTimecodesButton(show: Boolean) = viewModelScope.launch {
        repo.updateSettings { it.copy(showTimecodesButton = show) }
    }

    fun setMetadataProvider(provider: MetadataProvider) = viewModelScope.launch {
        repo.updateSettings { it.copy(metadataProvider = provider) }
    }

    fun setTorrServerUrl(url: String) = viewModelScope.launch {
        val cleaned = url.trim().trimEnd('/').ifBlank { "http://127.0.0.1:8090" }
        repo.updateSettings { it.copy(torrServerUrl = cleaned) }
        checkTorrServerStatus(silent = false)
    }

    fun setJacRedUrl(url: String) = viewModelScope.launch {
        repo.updateSettings { it.copy(jacRedUrl = url.trim().trimEnd('/')) }
        _messages.tryEmit("Адрес JacRed сохранён")
    }

    fun setRamCacheSize(mb: Int) = viewModelScope.launch {
        repo.updateSettings { it.copy(ramCacheSizeMb = mb) }
        val s = settings.value
        val ok = repo.configureTorrServerCache(s.torrServerUrl, mb, s.lightweightMode)
        _messages.tryEmit(if (ok) "RAM-кэш TorrServer: $mb МБ" else "Сохранено ($mb МБ). Применится при подключении.")
    }

    fun setPlayerMode(mode: PlayerMode) = viewModelScope.launch {
        repo.updateSettings { it.copy(playerMode = mode) }
    }

    fun setAdBlockEnabled(enabled: Boolean) = viewModelScope.launch {
        repo.updateSettings { it.copy(adBlockEnabled = enabled) }
        AppLogger.info(if (enabled) "Блокировщик рекламы включён" else "Блокировщик рекламы выключен")
        _messages.tryEmit(if (enabled) "Блокировщик рекламы (uBlock) включён" else "Блокировщик рекламы выключен")
    }

    fun applyAppIcon(context: Context, iconId: String) = viewModelScope.launch {
        val ok = AppIconManager.apply(context, iconId)
        if (ok) {
            repo.updateSettings { it.copy(selectedIconId = iconId) }
            _messages.tryEmit("Иконка изменена. Лаунчер обновит её через несколько секунд.")
        } else {
            _messages.tryEmit("Не удалось переключить иконку")
        }
    }

    fun checkTorrServerStatus(silent: Boolean = false) = viewModelScope.launch {
        _isCheckingServer.value = true
        val url = settings.value.torrServerUrl
        val ver = repo.checkTorrServer(url)
        _torrServerStatus.value = ver
        _isCheckingServer.value = false
        if (ver != null) {
            AppLogger.info("TorrServer доступен: $ver ($url)")
            if (!silent) _messages.tryEmit("TorrServer подключён: $ver")
        } else {
            if (!silent) _messages.tryEmit("TorrServer недоступен по адресу $url")
        }
    }

    fun syncTorrServerList() = viewModelScope.launch {
        val url = settings.value.torrServerUrl
        val res = repo.syncServerTorrents(url)
        res.onSuccess { count ->
            _messages.tryEmit("Получено раздач с TorrServer: $count")
        }.onFailure { err ->
            _messages.tryEmit("Ошибка TorrServer: ${err.message}")
        }
    }

    fun ensureEmbeddedTorrServer(context: Context) {
        if (!TorrServerService.hasEmbeddedBinary(context)) return
        val port = TorrServerService.parseLocalPort(settings.value.torrServerUrl) ?: return
        if (!TorrServerService.isRunning.value) {
            TorrServerService.start(context.applicationContext, port)
        }
        viewModelScope.launch {
            repeat(12) {
                delay(700L)
                val ver = repo.checkTorrServer(settings.value.torrServerUrl)
                if (ver != null) {
                    _torrServerStatus.value = ver
                    return@launch
                }
            }
        }
    }

    fun startEmbeddedTorrServer(context: Context) {
        val port = TorrServerService.parseLocalPort(settings.value.torrServerUrl) ?: TorrServerService.DEFAULT_PORT
        TorrServerService.start(context.applicationContext, port)
        viewModelScope.launch {
            repeat(12) {
                delay(600L)
                val ver = repo.checkTorrServer(settings.value.torrServerUrl)
                if (ver != null) {
                    _torrServerStatus.value = ver
                    _messages.tryEmit("Встроенный TorrServer запущен: $ver")
                    return@launch
                }
            }
            checkTorrServerStatus(silent = false)
        }
    }

    fun stopEmbeddedTorrServer(context: Context) {
        TorrServerService.stop(context.applicationContext)
        _torrServerStatus.value = null
        _messages.tryEmit("Встроенный TorrServer остановлен")
    }

    fun checkForUpdates(context: Context) = viewModelScope.launch {
        if (_updateState.value.isChecking || _updateState.value.isDownloading) return@launch
        _updateState.value = _updateState.value.copy(isChecking = true, message = null)
        val okHttp = (context.applicationContext as AnimeStreamApplication).container.okHttpClient
        val res = AppUpdater.checkLatest(okHttp)
        res.onSuccess { info ->
            if (info != null) {
                _updateState.value = _updateState.value.copy(
                    isChecking = false,
                    available = info,
                    message = "Доступна версия ${info.version}"
                )
            } else {
                _updateState.value = _updateState.value.copy(
                    isChecking = false,
                    available = null,
                    message = "У вас последняя версия"
                )
            }
        }.onFailure { err ->
            _updateState.value = _updateState.value.copy(
                isChecking = false,
                message = "Ошибка проверки: ${err.message}"
            )
        }
    }

    fun downloadAndInstallUpdate(context: Context) = viewModelScope.launch {
        val info = _updateState.value.available ?: return@launch
        if (_updateState.value.isDownloading) return@launch
        _updateState.value = _updateState.value.copy(isDownloading = true, progress = 0f, message = "Загрузка ${info.version}...")
        val okHttp = (context.applicationContext as AnimeStreamApplication).container.okHttpClient
        val result = AppUpdater.downloadAndInstall(context.applicationContext, okHttp, info) { p ->
            _updateState.value = _updateState.value.copy(progress = p)
        }
        when (result) {
            is UpdateInstallResult.LaunchedInstaller -> {
                _updateState.value = _updateState.value.copy(
                    isDownloading = false,
                    progress = 1f,
                    message = "Открыт установщик. Данные сохранятся."
                )
            }
            is UpdateInstallResult.NeedsInstallPermission -> {
                _updateState.value = _updateState.value.copy(
                    isDownloading = false,
                    message = "Разрешите установку из этого источника и нажмите снова."
                )
                _messages.tryEmit("Разрешите установку APK для AnimeStream и повторите")
            }
            is UpdateInstallResult.Error -> {
                _updateState.value = _updateState.value.copy(
                    isDownloading = false,
                    message = result.message
                )
                _messages.tryEmit(result.message)
            }
        }
    }

    // Search
    fun updateSearchQuery(query: String) {
        _searchState.value = _searchState.value.copy(query = query)
    }

    fun updateMagnetInput(input: String) {
        _searchState.value = _searchState.value.copy(magnetInput = input)
    }

    fun runSearch(customQuery: String? = null) {
        val query = (customQuery ?: _searchState.value.query).trim()
        if (query.isEmpty()) return
        searchJob?.cancel()
        _searchState.value = _searchState.value.copy(
            query = query,
            isSearching = true,
            error = null
        )
        searchJob = viewModelScope.launch {
            try {
                val s = settings.value
                coroutineScope {
                    val cardsDeferred = async { repo.searchAnime(query, s.metadataProvider) }
                    val rutorDeferred = async { repo.searchRutor(s.torrServerUrl, query) }
                    val nyaaDeferred = async { repo.searchNyaa(query) }
                    val nnmDeferred = async { repo.searchNNMClub(query) }
                    val jacRedDeferred = async { repo.searchJacRed(s.jacRedUrl, query) }

                    val cards = cardsDeferred.await()
                    val allTorrents = (
                        rutorDeferred.await() +
                            nnmDeferred.await() +
                            nyaaDeferred.await() +
                            jacRedDeferred.await()
                        )
                        .distinctBy { it.magnet.substringBefore("&").lowercase() }
                        .sortedByDescending { it.seeders }

                    _searchState.value = _searchState.value.copy(
                        isSearching = false,
                        animeCards = cards,
                        torrentResults = allTorrents,
                        error = if (cards.isEmpty() && allTorrents.isEmpty()) {
                            "Ничего не найдено. Проверьте интернет, адрес JacRed или VPN."
                        } else null
                    )
                }
            } catch (_: CancellationException) {
                // ignore cancelled search
            } catch (e: Exception) {
                _searchState.value = _searchState.value.copy(
                    isSearching = false,
                    error = "Ошибка поиска: ${e.message}"
                )
            }
        }
    }

    fun openAnimeCardDetail(card: AnimeCard) {
        _selectedAnimeCard.value = card
    }

    fun closeAnimeCardDetail() {
        _selectedAnimeCard.value = null
    }

    fun addAnimeToYummyLibrary(card: AnimeCard, status: WatchStatus) = viewModelScope.launch {
        val targetId = card.yummyId ?: card.id
        val entry = YummyLibraryEntry(
            id = targetId,
            title = card.displayTitle,
            originalTitle = card.name,
            posterUrl = card.posterUrl,
            score = card.score?.toDoubleOrNull(),
            year = card.airedOn,
            status = status,
            watchedEpisodes = 0,
            totalEpisodes = card.episodes,
            updatedAtMillis = System.currentTimeMillis()
        )
        repo.saveYummyEntry(entry)
        repo.pushYummyStatusIfConnected(targetId, status, profile.value)
        _selectedAnimeCard.value = null
        _messages.tryEmit("«${card.displayTitle}» → ${status.title}")
    }

    fun updateYummyEntryStatus(entry: YummyLibraryEntry, status: WatchStatus) = viewModelScope.launch {
        val updated = entry.copy(status = status, updatedAtMillis = System.currentTimeMillis())
        repo.saveYummyEntry(updated)
        repo.pushYummyStatusIfConnected(entry.id, status, profile.value)
        _messages.tryEmit("Статус обновлён: ${status.title}")
    }

    fun deleteYummyEntry(id: Int) = viewModelScope.launch {
        repo.deleteYummyEntry(id)
        _messages.tryEmit("Удалено из библиотеки")
    }

    fun openOnlinePlayer(entry: YummyLibraryEntry) {
        _selectedAnimeCard.value = null
        navigateTo(AppScreen.OnlinePlayer(entry.id, entry.title))
        loadYummyVideos(entry.id, fallbackTitle = entry.title)
    }

    fun openOnlinePlayerForCard(card: AnimeCard) {
        _selectedAnimeCard.value = null
        viewModelScope.launch {
            val yId = card.yummyId ?: repo.findYummyAnimeId(card.displayTitle)
            if (yId == null) {
                _messages.tryEmit("Тайтл не найден на YummyAnime")
                return@launch
            }
            val existing = yummyEntries.value.firstOrNull { it.id == yId }
            if (existing == null) {
                repo.saveYummyEntry(
                    YummyLibraryEntry(
                        id = yId,
                        title = card.displayTitle,
                        originalTitle = card.name,
                        posterUrl = card.posterUrl,
                        score = card.score?.toDoubleOrNull(),
                        year = card.airedOn,
                        status = WatchStatus.WATCHING,
                        totalEpisodes = card.episodes
                    )
                )
            }
            navigateTo(AppScreen.OnlinePlayer(yId, card.displayTitle))
            loadYummyVideos(yId, fallbackTitle = card.displayTitle)
        }
    }

    fun loadYummyVideos(animeId: Int, fallbackTitle: String? = null) = viewModelScope.launch {
        _isLoadingVideos.value = true
        _onlineVideos.value = emptyList()
        var list = repo.fetchYummyVideos(animeId)
        if (list.isEmpty() && !fallbackTitle.isNullOrBlank()) {
            val altId = repo.findYummyAnimeId(fallbackTitle)
            if (altId != null && altId != animeId) {
                list = repo.fetchYummyVideos(altId)
            }
        }
        _onlineVideos.value = list
        _isLoadingVideos.value = false
    }

    fun markYummyEpisodeWatched(animeId: Int, episodeNum: Int) = viewModelScope.launch {
        val entry = yummyEntries.value.firstOrNull { it.id == animeId } ?: return@launch
        val nextWatched = maxOf(entry.watchedEpisodes, episodeNum)
        val nextStatus = if (entry.totalEpisodes != null && entry.totalEpisodes > 0 && nextWatched >= entry.totalEpisodes) {
            WatchStatus.COMPLETED
        } else {
            WatchStatus.WATCHING
        }
        repo.saveYummyEntry(
            entry.copy(
                watchedEpisodes = nextWatched,
                status = nextStatus,
                updatedAtMillis = System.currentTimeMillis()
            )
        )
        if (nextStatus != entry.status) {
            repo.pushYummyStatusIfConnected(animeId, nextStatus, profile.value)
        }
        _messages.tryEmit("Отмечена серия $nextWatched")
    }

    // Torrents
    fun addSearchResultTorrent(result: SearchResult, posterUrl: String? = null) = viewModelScope.launch {
        val baseUrl = settings.value.torrServerUrl
        val res = repo.addTorrentMagnet(baseUrl, result.magnet, result.title, posterUrl, result.source)
        res.onSuccess { record ->
            _messages.tryEmit("Добавлено: ${record.title}")
            navigateTo(AppScreen.TorrentDetail(record.hash))
            refreshTorrent(record)
        }.onFailure { err ->
            _messages.tryEmit("TorrServer недоступен (${err.message}). Можно открыть magnet вручную.")
        }
    }

    fun addManualMagnet() = viewModelScope.launch {
        val raw = _searchState.value.magnetInput.trim()
        if (raw.isEmpty()) return@launch
        val baseUrl = settings.value.torrServerUrl
        val res = repo.addTorrentMagnet(baseUrl, raw, "", null, "Вручную")
        res.onSuccess { record ->
            _searchState.value = _searchState.value.copy(magnetInput = "")
            _messages.tryEmit("Добавлено: ${record.title}")
            navigateTo(AppScreen.TorrentDetail(record.hash))
            refreshTorrent(record)
        }.onFailure { err ->
            _messages.tryEmit("Не удалось добавить в TorrServer: ${err.message}")
        }
    }

    fun uploadTorrentUri(context: Context, uri: Uri) = viewModelScope.launch {
        val bytes = withContext(Dispatchers.IO) {
            runCatching { context.contentResolver.openInputStream(uri)?.use { it.readBytes() } }.getOrNull()
        }
        if (bytes == null || bytes.isEmpty()) {
            _messages.tryEmit("Не удалось прочитать .torrent файл")
            return@launch
        }
        val res = repo.uploadTorrentFile(settings.value.torrServerUrl, bytes, "upload.torrent")
        res.onSuccess { record ->
            _messages.tryEmit("Загружено: ${record.title}")
            navigateTo(AppScreen.TorrentDetail(record.hash))
            refreshTorrent(record)
        }.onFailure { err ->
            _messages.tryEmit("Ошибка загрузки: ${err.message}")
        }
    }

    fun refreshTorrent(record: TorrentRecord) = viewModelScope.launch {
        repo.refreshTorrentStat(settings.value.torrServerUrl, record)
    }

    fun preloadTorrentFile(record: TorrentRecord, file: TorrentFileStat) = viewModelScope.launch {
        _messages.tryEmit("Предзагрузка ${file.episodeLabel ?: file.fileName}…")
        repo.preloadFile(settings.value.torrServerUrl, record.hash, file.id)
        _messages.tryEmit("Буфер готов")
    }

    fun dropTorrentCache(record: TorrentRecord) = viewModelScope.launch {
        repo.dropTorrentCache(settings.value.torrServerUrl, record.hash)
        _messages.tryEmit("RAM-кэш раздачи сброшен")
    }

    fun updateTorrentStatus(record: TorrentRecord, status: WatchStatus) = viewModelScope.launch {
        repo.saveTorrent(record.copy(status = status, updatedAtMillis = System.currentTimeMillis()))
        _messages.tryEmit("Статус: ${status.title}")
    }

    fun toggleTorrentEpisodeWatched(record: TorrentRecord, episodeNum: Int) = viewModelScope.launch {
        val updatedSet = record.watchedEpisodes.toMutableSet()
        if (!updatedSet.add(episodeNum)) updatedSet.remove(episodeNum)
        val total = record.totalEpisodesEstimate
        val nextStatus = if (total > 0 && updatedSet.size >= total) WatchStatus.COMPLETED else record.status
        repo.saveTorrent(
            record.copy(
                watchedEpisodes = updatedSet,
                status = nextStatus,
                updatedAtMillis = System.currentTimeMillis()
            )
        )
    }

    fun deleteTorrent(record: TorrentRecord) = viewModelScope.launch {
        repo.deleteTorrent(record.hash, removeFromServer = true, torrServerUrl = settings.value.torrServerUrl)
        if (_screenStack.value.lastOrNull() is AppScreen.TorrentDetail) navigateBack()
        _messages.tryEmit("Раздача удалена")
    }

    fun buildStreamUrl(record: TorrentRecord, file: TorrentFileStat): String =
        repo.streamUrl(settings.value.torrServerUrl, record.hash, file.id)

    fun openBuiltInPlayer(record: TorrentRecord, file: TorrentFileStat, startSeconds: Int) {
        val range = file.episodeRange
        navigateTo(
            AppScreen.MediaPlayer(
                torrentHash = record.hash,
                title = record.title,
                streamUrl = buildStreamUrl(record, file),
                fileId = file.id,
                episodeRangeStart = range?.first,
                episodeRangeEnd = range?.second,
                episodeLabel = file.episodeLabel ?: file.fileName,
                startSeconds = startSeconds
            )
        )
    }

    fun recordTorrentPlaybackProgress(
        hash: String,
        fileId: Int,
        rangeStart: Int?,
        rangeEnd: Int?,
        positionSeconds: Int,
        durationSeconds: Int
    ) = viewModelScope.launch {
        val existing = torrents.value.firstOrNull { it.hash == hash } ?: return@launch
        val updatedSet = existing.watchedEpisodes.toMutableSet()
        // Auto-mark watched when >= 85% watched or merged-pack segment threshold crossed
        if (durationSeconds > 60 && positionSeconds.toDouble() / durationSeconds >= 0.85) {
            if (rangeStart != null && rangeEnd != null) {
                for (ep in rangeStart..rangeEnd) updatedSet += ep
            }
        } else if (rangeStart != null && rangeEnd != null && rangeEnd > rangeStart && durationSeconds > 0) {
            val count = (rangeEnd - rangeStart + 1)
            val epLen = durationSeconds.toDouble() / count
            val completedCount = (positionSeconds / epLen).toInt()
            for (i in 0 until completedCount) {
                updatedSet += (rangeStart + i)
            }
        }
        repo.saveTorrent(
            existing.copy(
                selectedFileId = fileId,
                lastWatchedFileId = fileId,
                resumeSeconds = positionSeconds,
                watchedEpisodes = updatedSet,
                updatedAtMillis = System.currentTimeMillis()
            )
        )
    }

    // Profile dialog
    fun setProfileDialogVisible(visible: Boolean) {
        _profileError.value = null
        _showProfileDialog.value = visible
    }

    fun connectPublicYummy(identifier: String) = viewModelScope.launch {
        _isSyncingProfile.value = true
        _profileError.value = null
        val res = repo.connectPublicProfile(identifier)
        _isSyncingProfile.value = false
        res.onSuccess {
            _messages.tryEmit("Профиль подключён: ${it.nickname}")
            _showProfileDialog.value = false
        }.onFailure {
            _profileError.value = it.message ?: "Ошибка подключения"
        }
    }

    fun connectYummyWithToken(token: String) = viewModelScope.launch {
        _isSyncingProfile.value = true
        _profileError.value = null
        val res = repo.connectByToken(token)
        _isSyncingProfile.value = false
        res.onSuccess {
            _messages.tryEmit("Аккаунт подключён: ${it.nickname}")
            _showProfileDialog.value = false
        }.onFailure {
            _profileError.value = it.message ?: "Неверный токен"
        }
    }

    fun loginYummy(login: String, password: String) = viewModelScope.launch {
        _isSyncingProfile.value = true
        _profileError.value = null
        val res = repo.loginYummy(login, password)
        _isSyncingProfile.value = false
        res.onSuccess {
            _messages.tryEmit("Вход выполнен: ${it.nickname}")
            _showProfileDialog.value = false
        }.onFailure {
            _profileError.value = it.message ?: "Ошибка входа"
        }
    }

    fun syncProfileNow() = viewModelScope.launch {
        val p = profile.value
        if (!p.isConnected) return@launch
        _isSyncingProfile.value = true
        val res = repo.syncYummyLists(p)
        _isSyncingProfile.value = false
        res.onSuccess { count -> _messages.tryEmit("Синхронизировано: $count тайтлов") }
            .onFailure { _messages.tryEmit("Ошибка синхронизации: ${it.message}") }
    }

    fun disconnectProfile() = viewModelScope.launch {
        repo.disconnectProfile()
        _messages.tryEmit("Профиль отключён")
    }

    // Cache & Backups
    fun refreshCacheSize(context: Context) = viewModelScope.launch(Dispatchers.IO) {
        val bytes = context.cacheDir.resolve("posters_cache").walkTopDown().filter { it.isFile }.sumOf { it.length() }
        _cacheSizeText.value = formatBytes(bytes)
    }

    @OptIn(ExperimentalCoilApi::class)
    fun clearPosterCache(context: Context) = viewModelScope.launch(Dispatchers.IO) {
        context.imageLoader.memoryCache?.clear()
        context.imageLoader.diskCache?.clear()
        context.cacheDir.resolve("posters_cache").deleteRecursively()
        _cacheSizeText.value = "0 Б"
        AppLogger.info("Кэш постеров очищен")
        _messages.tryEmit("Кэш постеров очищен")
    }

    fun exportJsonBackup(context: Context, uri: Uri) = viewModelScope.launch(Dispatchers.IO) {
        val json = BackupManager.buildJsonBackup(
            settings = settings.value,
            profile = profile.value,
            yummyEntries = yummyEntries.value,
            torrents = torrents.value
        )
        val ok = BackupManager.writeTextToUri(context, uri, json)
        _messages.tryEmit(if (ok) "Резервная копия .json сохранена" else "Ошибка сохранения файла")
    }

    fun importJsonBackup(context: Context, uri: Uri) = viewModelScope.launch {
        val raw = withContext(Dispatchers.IO) { BackupManager.readTextFromUri(context, uri) }
        val parsed = raw?.let { BackupManager.parseJsonBackup(it) }
        if (parsed == null) {
            _messages.tryEmit("Неверный формат резервной копии JSON")
            return@launch
        }
        repo.restoreBackup(parsed)
        _messages.tryEmit("Импортировано: ${parsed.yummyEntries.size} YummyAnime, ${parsed.torrents.size} торрентов")
    }

    fun exportMarkdownHistory(context: Context, uri: Uri) = viewModelScope.launch(Dispatchers.IO) {
        val md = BackupManager.buildMarkdownExport(yummyEntries.value, torrents.value)
        val ok = BackupManager.writeTextToUri(context, uri, md)
        _messages.tryEmit(if (ok) "История экспортирована в .md" else "Ошибка экспорта .md")
    }

    class Factory(private val repo: AnimeRepository) : ViewModelProvider.Factory {
        @Suppress("UNCHECKED_CAST")
        override fun <T : ViewModel> create(modelClass: Class<T>): T = MainViewModel(repo) as T
    }
}
