package com.example.ui

import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Home
import androidx.compose.material.icons.filled.Search
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material.icons.outlined.Home
import androidx.compose.material.icons.outlined.Search
import androidx.compose.material.icons.outlined.Settings
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.NavigationBar
import androidx.compose.material3.NavigationBarItem
import androidx.compose.material3.NavigationRail
import androidx.compose.material3.NavigationRailItem
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.example.core.AppLogger
import com.example.data.model.WatchStatus
import com.example.ui.components.AnimeCardDetailDialog
import com.example.ui.components.YummyProfileDialog
import com.example.ui.player.MediaPlayerScreen
import com.example.ui.player.OnlinePlayerScreen
import com.example.ui.screens.HomeScreen
import com.example.ui.screens.SearchScreen
import com.example.ui.screens.SettingsScreen
import com.example.ui.screens.TorrentDetailScreen
import com.example.ui.theme.LocalAnimeColors

@Composable
fun AnimeStreamApp(vm: MainViewModel) {
    val context = LocalContext.current
    val colors = LocalAnimeColors.current
    val snackbarHostState = remember { SnackbarHostState() }

    val settings by vm.settings.collectAsStateWithLifecycle()
    val profile by vm.profile.collectAsStateWithLifecycle()
    val yummyEntries by vm.yummyEntries.collectAsStateWithLifecycle()
    val torrents by vm.torrents.collectAsStateWithLifecycle()
    val currentScreen by vm.currentScreen.collectAsStateWithLifecycle()
    val libraryTab by vm.libraryTab.collectAsStateWithLifecycle()
    val settingsTab by vm.settingsTab.collectAsStateWithLifecycle()
    val searchState by vm.searchState.collectAsStateWithLifecycle()
    val torrServerVersion by vm.torrServerStatus.collectAsStateWithLifecycle()
    val isCheckingServer by vm.isCheckingServer.collectAsStateWithLifecycle()
    val embeddedServerRunning by vm.embeddedServerRunning.collectAsStateWithLifecycle()
    val updateState by vm.updateState.collectAsStateWithLifecycle()

    LaunchedEffect(Unit) {
        vm.ensureEmbeddedTorrServer(context)
    }
    val onlineVideos by vm.onlineVideos.collectAsStateWithLifecycle()
    val isLoadingVideos by vm.isLoadingVideos.collectAsStateWithLifecycle()
    val isSyncingProfile by vm.isSyncingProfile.collectAsStateWithLifecycle()
    val profileError by vm.profileError.collectAsStateWithLifecycle()
    val showProfileDialog by vm.showProfileDialog.collectAsStateWithLifecycle()
    val selectedCard by vm.selectedAnimeCard.collectAsStateWithLifecycle()
    val cacheSizeText by vm.cacheSizeText.collectAsStateWithLifecycle()
    val logs by AppLogger.entries.collectAsStateWithLifecycle()
    val blockedAdsCount by com.example.core.AdBlocker.blockedCount.collectAsStateWithLifecycle()

    LaunchedEffect(Unit) {
        vm.messages.collect { msg ->
            snackbarHostState.showSnackbar(msg)
        }
    }

    val isTopLevelChrome = currentScreen is AppScreen.Home ||
        currentScreen is AppScreen.Search ||
        currentScreen is AppScreen.Settings

    BackHandler(enabled = currentScreen != AppScreen.Home) {
        vm.navigateBack()
    }

    // Full-screen player routes bypass top-level navigation chrome
    when (val screen = currentScreen) {
        is AppScreen.MediaPlayer -> {
            val torrent = torrents.firstOrNull { it.hash == screen.torrentHash }
            val isWatched = screen.episodeRangeStart != null &&
                screen.episodeRangeEnd != null &&
                torrent != null &&
                (screen.episodeRangeStart..screen.episodeRangeEnd).all { it in torrent.watchedEpisodes }
            MediaPlayerScreen(
                title = screen.title,
                streamUrl = screen.streamUrl,
                startSeconds = screen.startSeconds,
                lightweightMode = settings.lightweightMode,
                episodeLabel = screen.episodeLabel,
                isEpisodeWatched = isWatched,
                onProgressTick = { pos, dur ->
                    vm.recordTorrentPlaybackProgress(
                        hash = screen.torrentHash,
                        fileId = screen.fileId,
                        rangeStart = screen.episodeRangeStart,
                        rangeEnd = screen.episodeRangeEnd,
                        positionSeconds = pos,
                        durationSeconds = dur
                    )
                },
                onToggleWatched = {
                    val t = torrent ?: return@MediaPlayerScreen
                    val ep = screen.episodeRangeStart ?: return@MediaPlayerScreen
                    vm.toggleTorrentEpisodeWatched(t, ep)
                },
                onBack = { vm.navigateBack() }
            )
            return
        }

        is AppScreen.OnlinePlayer -> {
            val entry = yummyEntries.firstOrNull { it.id == screen.animeId }
            OnlinePlayerScreen(
                title = screen.title,
                videos = onlineVideos,
                isLoading = isLoadingVideos,
                watchedEpisodes = entry?.watchedEpisodes ?: 0,
                adBlockEnabled = settings.adBlockEnabled,
                blockedAdsCount = blockedAdsCount,
                onRetry = { vm.loadYummyVideos(screen.animeId, fallbackTitle = screen.title) },
                onMarkWatchedUpTo = { ep -> vm.markYummyEpisodeWatched(screen.animeId, ep) },
                onBack = { vm.navigateBack() }
            )
            return
        }

        else -> Unit
    }

    BoxWithConstraints(
        modifier = Modifier
            .fillMaxSize()
            .background(colors.canvas)
    ) {
        val useNavRail = maxWidth >= 680.dp

        Scaffold(
            modifier = Modifier.fillMaxSize(),
            containerColor = colors.canvas,
            contentWindowInsets = WindowInsets.safeDrawing,
            snackbarHost = { SnackbarHost(snackbarHostState) },
            bottomBar = {
                if (!useNavRail && isTopLevelChrome) {
                    NavigationBar(containerColor = colors.sidebar) {
                        BottomNavItem(
                            label = "Витрина",
                            selected = currentScreen is AppScreen.Home,
                            selectedIcon = Icons.Filled.Home,
                            unselectedIcon = Icons.Outlined.Home,
                            tag = "nav_home",
                            onClick = { vm.switchTopLevel(AppScreen.Home) }
                        )
                        BottomNavItem(
                            label = "Поиск",
                            selected = currentScreen is AppScreen.Search,
                            selectedIcon = Icons.Filled.Search,
                            unselectedIcon = Icons.Outlined.Search,
                            tag = "nav_search",
                            onClick = { vm.switchTopLevel(AppScreen.Search) }
                        )
                        BottomNavItem(
                            label = "Настройки",
                            selected = currentScreen is AppScreen.Settings,
                            selectedIcon = Icons.Filled.Settings,
                            unselectedIcon = Icons.Outlined.Settings,
                            tag = "nav_settings",
                            onClick = { vm.switchTopLevel(AppScreen.Settings) }
                        )
                    }
                }
            }
        ) { innerPadding ->
            Row(
                modifier = Modifier
                    .fillMaxSize()
                    .padding(innerPadding)
            ) {
                if (useNavRail && isTopLevelChrome) {
                    NavigationRail(
                        containerColor = colors.sidebar,
                        modifier = Modifier.windowInsetsPadding(WindowInsets(0, 0, 0, 0))
                    ) {
                        NavigationRailItem(
                            selected = currentScreen is AppScreen.Home,
                            onClick = { vm.switchTopLevel(AppScreen.Home) },
                            icon = {
                                Icon(
                                    if (currentScreen is AppScreen.Home) Icons.Filled.Home else Icons.Outlined.Home,
                                    contentDescription = "Витрина"
                                )
                            },
                            label = { Text("Витрина") },
                            modifier = Modifier.testTag("rail_home")
                        )
                        NavigationRailItem(
                            selected = currentScreen is AppScreen.Search,
                            onClick = { vm.switchTopLevel(AppScreen.Search) },
                            icon = {
                                Icon(
                                    if (currentScreen is AppScreen.Search) Icons.Filled.Search else Icons.Outlined.Search,
                                    contentDescription = "Поиск"
                                )
                            },
                            label = { Text("Поиск") },
                            modifier = Modifier.testTag("rail_search")
                        )
                        NavigationRailItem(
                            selected = currentScreen is AppScreen.Settings,
                            onClick = { vm.switchTopLevel(AppScreen.Settings) },
                            icon = {
                                Icon(
                                    if (currentScreen is AppScreen.Settings) Icons.Filled.Settings else Icons.Outlined.Settings,
                                    contentDescription = "Настройки"
                                )
                            },
                            label = { Text("Настройки") },
                            modifier = Modifier.testTag("rail_settings")
                        )
                    }
                }

                Box(modifier = Modifier.weight(1f).fillMaxSize()) {
                    val contentBody: @Composable (AppScreen) -> Unit = { screen ->
                        when (screen) {
                            AppScreen.Home -> HomeScreen(
                                settings = settings,
                                profile = profile,
                                activeTab = libraryTab,
                                yummyEntries = yummyEntries,
                                torrents = torrents,
                                torrServerVersion = torrServerVersion,
                                onSelectWorkspace = vm::setWorkspace,
                                onSelectTab = vm::setLibraryTab,
                                onSelectSort = vm::setSortOrder,
                                onOpenSearch = { vm.switchTopLevel(AppScreen.Search) },
                                onOpenProfile = { vm.setProfileDialogVisible(true) },
                                onOpenYummyEntry = vm::openOnlinePlayer,
                                onOpenTorrent = { vm.navigateTo(AppScreen.TorrentDetail(it.hash)) }
                            )

                            AppScreen.Search -> SearchScreen(
                                state = searchState,
                                provider = settings.metadataProvider,
                                torrServerOnline = torrServerVersion != null,
                                onQueryChange = vm::updateSearchQuery,
                                onMagnetChange = vm::updateMagnetInput,
                                onSearch = { vm.runSearch() },
                                onCardClick = vm::openAnimeCardDetail,
                                onAddTorrent = { vm.addSearchResultTorrent(it) },
                                onAddManualMagnet = vm::addManualMagnet,
                                onUploadTorrentFile = { uri -> vm.uploadTorrentUri(context, uri) }
                            )

                            AppScreen.Settings -> SettingsScreen(
                                settings = settings,
                                activeTab = settingsTab,
                                torrServerVersion = torrServerVersion,
                                isCheckingServer = isCheckingServer,
                                embeddedServerRunning = embeddedServerRunning,
                                updateState = updateState,
                                cacheSizeText = cacheSizeText,
                                logs = logs,
                                onSelectTab = vm::setSettingsTab,
                                onThemeChange = vm::setThemeMode,
                                onCombineWorkspacesChange = vm::setCombineWorkspaces,
                                onAnimationsChange = vm::setAnimationsEnabled,
                                onIconSelected = { vm.applyAppIcon(context, it) },
                                onProviderChange = vm::setMetadataProvider,
                                onPlayerModeChange = vm::setPlayerMode,
                                onLightweightChange = vm::setLightweightMode,
                                onTimecodesChange = vm::setShowTimecodesButton,
                                onAdBlockChange = vm::setAdBlockEnabled,
                                blockedAdsCount = blockedAdsCount,
                                onResetAdBlockCount = { com.example.core.AdBlocker.resetCounter() },
                                onRamCacheChange = vm::setRamCacheSize,
                                onTorrServerUrlSave = vm::setTorrServerUrl,
                                onStartEmbeddedServer = { vm.startEmbeddedTorrServer(context) },
                                onStopEmbeddedServer = { vm.stopEmbeddedTorrServer(context) },
                                onCheckUpdates = { vm.checkForUpdates(context) },
                                onInstallUpdate = { vm.downloadAndInstallUpdate(context) },
                                onJacRedUrlSave = vm::setJacRedUrl,
                                onSyncTorrServerList = vm::syncTorrServerList,
                                onClearCache = { vm.clearPosterCache(context) },
                                onRefreshCacheSize = { vm.refreshCacheSize(context) },
                                onExportMd = { vm.exportMarkdownHistory(context, it) },
                                onExportJson = { vm.exportJsonBackup(context, it) },
                                onImportJson = { vm.importJsonBackup(context, it) }
                            )

                            is AppScreen.TorrentDetail -> {
                                val record = torrents.firstOrNull { it.hash == screen.hash }
                                if (record != null) {
                                    TorrentDetailScreen(
                                        record = record,
                                        playerMode = settings.playerMode,
                                        showTimecodesButton = settings.showTimecodesButton,
                                        streamUrlFor = { file -> vm.buildStreamUrl(record, file) },
                                        onPlayBuiltIn = { file, startSec ->
                                            vm.openBuiltInPlayer(record, file, startSec)
                                        },
                                        onPreload = { file -> vm.preloadTorrentFile(record, file) },
                                        onRefresh = { vm.refreshTorrent(record) },
                                        onDropCache = { vm.dropTorrentCache(record) },
                                        onDelete = { vm.deleteTorrent(record) },
                                        onStatusChange = { vm.updateTorrentStatus(record, it) },
                                        onToggleEpisodeWatched = { vm.toggleTorrentEpisodeWatched(record, it) },
                                        onBack = { vm.navigateBack() }
                                    )
                                } else {
                                    HomeScreen(
                                        settings = settings,
                                        profile = profile,
                                        activeTab = libraryTab,
                                        yummyEntries = yummyEntries,
                                        torrents = torrents,
                                        torrServerVersion = torrServerVersion,
                                        onSelectWorkspace = vm::setWorkspace,
                                        onSelectTab = vm::setLibraryTab,
                                        onSelectSort = vm::setSortOrder,
                                        onOpenSearch = { vm.switchTopLevel(AppScreen.Search) },
                                        onOpenProfile = { vm.setProfileDialogVisible(true) },
                                        onOpenYummyEntry = vm::openOnlinePlayer,
                                        onOpenTorrent = { vm.navigateTo(AppScreen.TorrentDetail(it.hash)) }
                                    )
                                }
                            }

                            is AppScreen.MediaPlayer, is AppScreen.OnlinePlayer -> Unit
                        }
                    }

                    if (settings.animationsEnabled) {
                        AnimatedContent(
                            targetState = currentScreen,
                            transitionSpec = { fadeIn() togetherWith fadeOut() },
                            label = "screen_transition"
                        ) { target ->
                            contentBody(target)
                        }
                    } else {
                        contentBody(currentScreen)
                    }
                }
            }
        }
    }

    // Overlays
    selectedCard?.let { card ->
        AnimeCardDetailDialog(
            card = card,
            onDismiss = vm::closeAnimeCardDetail,
            onWatchOnline = { vm.openOnlinePlayerForCard(card) },
            onAddStatus = { st -> vm.addAnimeToYummyLibrary(card, st) }
        )
    }

    if (showProfileDialog) {
        YummyProfileDialog(
            profile = profile,
            watchingCount = yummyEntries.count { it.status == WatchStatus.WATCHING },
            completedCount = yummyEntries.count { it.status == WatchStatus.COMPLETED },
            plannedCount = yummyEntries.count { it.status == WatchStatus.PLANNED },
            onHoldCount = yummyEntries.count { it.status == WatchStatus.ON_HOLD },
            isSyncing = isSyncingProfile,
            error = profileError,
            onConnectPublic = vm::connectPublicYummy,
            onLogin = vm::loginYummy,
            onConnectToken = vm::connectYummyWithToken,
            onSync = vm::syncProfileNow,
            onDisconnect = vm::disconnectProfile,
            onDismiss = { vm.setProfileDialogVisible(false) }
        )
    }
}

@Composable
private fun androidx.compose.foundation.layout.RowScope.BottomNavItem(
    label: String,
    selected: Boolean,
    selectedIcon: androidx.compose.ui.graphics.vector.ImageVector,
    unselectedIcon: androidx.compose.ui.graphics.vector.ImageVector,
    tag: String,
    onClick: () -> Unit
) {
    NavigationBarItem(
        selected = selected,
        onClick = onClick,
        icon = {
            Icon(
                imageVector = if (selected) selectedIcon else unselectedIcon,
                contentDescription = label
            )
        },
        label = { Text(label, maxLines = 1) },
        modifier = Modifier.testTag(tag)
    )
}
