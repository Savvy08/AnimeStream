import Foundation
import SwiftUI

// состояние и логика приложения (local-first кэш, mpv ipc авто-трекинг)
@MainActor
final class AppViewModel: ObservableObject {
    @Published var serverVersion: String?
    @Published var serverStatus: String = "Подключение к TorrServer..."
    @Published var isServerReady: Bool = false
    @Published var isServerStarting: Bool = false
    @Published var hasPendingCoreRestart: Bool = false
    @Published var paramsAppliedNotice: Bool = false

    @Published var torrents: [TorrentItem] = []
    @Published var selectedTorrentHash: String?
    @Published var selectedDetails: TorrentItem?
    @Published var activeTab: LibraryTab = .watching
    @Published var librarySearch: String = ""
    @Published var detailSection: DetailSection = .home

    @Published var searchQuery: String = ""
    @Published var searchResults: [SearchResult] = []
    @Published var animeCards: [ShikimoriAnime] = []
    @Published var isSearching: Bool = false

    @Published var magnetInput: String = ""
    @Published var loadingFileId: Int?
    @Published var loadingEpisodeNumber: Int?
    @Published var probingFileKey: String?
    @Published var errorMessage: String?
    @Published var cacheSizeText: String = "Подсчет..."
    @Published var isPollingMetadata: Bool = false
    @Published var metadataTimedOutHash: String?
    @Published var isSyncingYummy: Bool = false
    @Published var yummyAuthError: String?

    @Published var appState: AppState

    private struct ActivePlaybackSession {
        let socketPath: String
        let torrentHash: String
        let fileId: Int
        let episodeNumber: Int?
        let mode: PerformanceMode
        let cores: Int
        let startedAt: Date
    }

    private let process = TorrServerProcess(port: 18095)
    private let client = TorrServerClient(port: 18095)
    private let store = ProgressStore()
    private var serverStartTask: Task<Bool, Never>?
    private var activePlayTask: Task<Void, Never>?
    private var ipcMonitorTask: Task<Void, Never>?
    private var metadataPollTask: Task<Void, Never>?
    private var activePlayback: ActivePlaybackSession?
    private var isShuttingDown = false
    private var lastDiskSaveAt: Date = .distantPast
    private var hasUnsavedProgress = false
    private var tabCountsCache: [LibraryTab: Int] = [:]

    private var torrServerDiskCacheDir: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return appSupport.appendingPathComponent("AnimeStream/torrserver/cache", isDirectory: true)
    }

    init() {
        let loaded = store.load()
        self.appState = loaded
        self.torrents = loaded.cachedTorrents
        if let first = self.torrents.first(where: { (loaded.progress[$0.hash]?.status ?? .watching) == .watching }) ?? self.torrents.first {
            self.selectedTorrentHash = first.hash
        }
        if loaded.lazyTorrServerStart {
            self.serverStatus = "TorrServer в ожидании"
        }
        // на старте применяем иконку только в памяти, без перезаписи .app и lsregister
        IconManager.apply(iconId: loaded.selectedIconId, persistToBundle: false)
        IINALauncher.cleanupStaleSockets()
        AppPalette.animationsEnabled = !loaded.disableAnimations
        applySystemAppearance(loaded.themeMode)
        migratePlannedToYummyLibraryIfNeeded()
        sanitizeInvalidPositions()
        rebuildTabCounts()
    }

    var uiAnimation: Animation? {
        appState.disableAnimations ? nil : .easeInOut(duration: 0.18)
    }

    func setDisableAnimations(_ disabled: Bool) {
        appState.disableAnimations = disabled
        AppPalette.animationsEnabled = !disabled
        store.save(appState)
    }

    func setShowTimecodesButton(_ show: Bool) {
        appState.showTimecodesButton = show
        store.save(appState)
    }

    // синхронное переключение системной темы без рассинхрона и блюра
    func applySystemAppearance(_ mode: AppThemeMode) {
        switch mode {
        case .system:
            NSApp.appearance = nil
        case .light:
            NSApp.appearance = NSAppearance(named: .aqua)
        case .dark:
            NSApp.appearance = NSAppearance(named: .darkAqua)
        }
        for window in NSApp.windows {
            window.appearance = NSApp.appearance
        }
    }

    // перенос старых планов в пространство yummyanime
    private func migratePlannedToYummyLibraryIfNeeded() {
        var changed = false
        for plan in appState.plannedAnimes {
            if !appState.yummyLibrary.contains(where: { $0.id == plan.id }) {
                let entry = YummyLibraryEntry(
                    id: plan.id,
                    title: plan.title,
                    originalTitle: plan.originalTitle,
                    posterURL: plan.posterURL,
                    score: plan.score.flatMap { Double($0) },
                    year: plan.year,
                    status: .planned
                )
                appState.yummyLibrary.append(entry)
                changed = true
            }
        }
        if changed {
            store.save(appState)
        }
    }

    // автоочистка битых позиций вне интервала серии для всех аниме
    private func sanitizeInvalidPositions() {
        var changed = false
        for torrent in torrents {
            guard var prog = appState.progress[torrent.hash] else { continue }
            for file in torrent.videoFiles where file.isMultiEpisodePack {
                let dur = cachedDuration(hash: torrent.hash, fileId: file.id)
                for ep in file.individualEpisodes {
                    if let sec = prog.episodePositions[ep], !isPositionValid(sec, forEpisode: ep, in: file, totalDuration: dur) {
                        prog.episodePositions.removeValue(forKey: ep)
                        if prog.episodeStatuses[ep] == .watching && prog.lastEpisodeNumber != ep {
                            prog.episodeStatuses.removeValue(forKey: ep)
                        }
                        changed = true
                    }
                }
            }
            if changed {
                appState.progress[torrent.hash] = prog
            }
        }
        if changed {
            store.save(appState)
            AppLogger.shared.info("Очищены некорректные позиции серий вне диапазона")
        }
    }

    private func isPositionValid(_ seconds: Int, forEpisode ep: Int, in file: TorrentFileStat, totalDuration: Double?) -> Bool {
        guard file.isMultiEpisodePack, let (a, b) = file.episodeRange, ep >= a, ep <= b else { return true }
        let start = file.estimatedStartSeconds(forEpisode: ep, totalDuration: totalDuration)
        let nextStart = ep < b
            ? file.estimatedStartSeconds(forEpisode: ep + 1, totalDuration: totalDuration)
            : Int(totalDuration ?? Double((b - a + 1) * 1050))
        let lower = max(0, start - 180)
        let upper = nextStart + 180
        return seconds >= lower && seconds <= upper
    }

    var preferredColorScheme: ColorScheme? {
        switch appState.themeMode {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    var visibleTabs: [LibraryTab] {
        appState.showAllTab
            ? [.watching, .completed, .planned, .onHold, .all]
            : [.watching, .completed, .planned, .onHold]
    }

    func setWorkspace(_ workspace: AppWorkspace) {
        appState.activeWorkspace = workspace
        rebuildTabCounts()
        store.save(appState)
    }

    func setCombineWorkspaces(_ combine: Bool) {
        appState.combineWorkspaces = combine
        rebuildTabCounts()
        store.save(appState)
    }

    func setSortOrder(_ order: LibrarySortOrder) {
        appState.sortOrder = order
        store.save(appState)
    }

    var selectedTorrent: TorrentItem? {
        if let details = selectedDetails, details.hash == selectedTorrentHash {
            return details
        }
        return torrents.first { $0.hash == selectedTorrentHash }
    }

    // инициализация при открытии окна с учетом ленивого старта и автопроверки обновлений
    func handleAppLaunch() async {
        if appState.autoCheckUpdates {
            Task {
                try? await Task.sleep(nanoseconds: 4_000_000_000)
                await AppUpdater.shared.checkForUpdatesSilently()
            }
        }
        if appState.lazyTorrServerStart {
            serverStatus = "TorrServer в ожидании"
            AppLogger.shared.info("Ленивый старт включен - TorrServer ждет обращения к торрентам")
            return
        }
        _ = await ensureServerStarted()
    }

    // гарантированный одиночный старт встроенного сервера в фоне (без фриза ui)
    @discardableResult
    func ensureServerStarted() async -> Bool {
        if isServerReady && process.isRunning {
            return true
        }
        if let runningTask = serverStartTask {
            return await runningTask.value
        }

        let task = Task<Bool, Never> { [weak self] in
            guard let self else { return false }
            self.isServerStarting = true
            self.errorMessage = nil
            self.serverStatus = "Запуск TorrServer..."
            let cores = self.appState.cpuCoreLimit
            let mode = self.appState.performanceMode
            let cacheMB = self.appState.cacheSizeMB
            let useDisk = self.appState.useDiskCache
            let diskDir = self.torrServerDiskCacheDir
            AppLogger.shared.info("Старт встроенного TorrServer (ядер: \(cores), режим: \(mode.rawValue))...")

            defer {
                self.isServerStarting = false
                self.serverStartTask = nil
            }

            do {
                if useDisk {
                    try? FileManager.default.createDirectory(at: diskDir, withIntermediateDirectories: true)
                }
                let procRef = self.process
                try await Task.detached(priority: .utility) {
                    try procRef.start(cpuCores: cores, mode: mode, cacheSizeMB: cacheMB)
                }.value

                if let version = await self.client.waitUntilReady(timeoutSeconds: 10) {
                    self.serverVersion = version
                    self.isServerReady = true
                    self.hasPendingCoreRestart = false
                    self.updateServerStatusLabel()
                    AppLogger.shared.info("TorrServer готов: \(version), RAM=\(cacheMB)MB, диск=\(useDisk), ядер=\(cores)")
                    try? await self.client.configureRamCache(
                        cacheSizeMB: cacheMB,
                        performanceMode: mode,
                        useDiskCache: useDisk,
                        diskCachePath: diskDir.path,
                        downloadRateLimitMB: self.appState.downloadRateLimitMB
                    )
                    await self.refreshTorrentsInternal(forceFetchSelected: false)
                    return true
                } else {
                    self.isServerReady = false
                    self.serverStatus = "TorrServer не запущен"
                    AppLogger.shared.warn("TorrServer не ответил за 10с")
                    return false
                }
            } catch {
                self.isServerReady = false
                self.serverStatus = "Ошибка запуска сервера"
                self.errorMessage = error.localizedDescription
                AppLogger.shared.error("Ошибка старта TorrServer: \(error.localizedDescription)")
                return false
            }
        }
        serverStartTask = task
        return await task.value
    }

    func startServer() async {
        _ = await ensureServerStarted()
    }

    private func updateServerStatusLabel() {
        guard isServerReady else {
            serverStatus = appState.lazyTorrServerStart
                ? "TorrServer в ожидании"
                : "TorrServer не запущен"
            return
        }
        let ver = serverVersion ?? ""
        serverStatus = ver.isEmpty ? "TorrServer запущен" : "TorrServer \(ver)"
    }

    // мгновенная проверка живого сокета iina без 30-секундной задержки
    private func isPlayerCurrentlyAlive() async -> Bool {
        if activePlayTask != nil { return true }
        guard let existing = activePlayback else { return false }
        let sock = existing.socketPath
        let alive = await Task.detached(priority: .utility) {
            MpvIPCClient(socketPath: sock).isAlive()
        }.value
        if !alive {
            ipcMonitorTask?.cancel()
            activePlayback = nil
        }
        return alive
    }

    // закрытие плеера прямо из приложения и немедленное применение новых параметров
    func closeActivePlayerAndApply() async {
        activePlayTask?.cancel()
        activePlayTask = nil
        ipcMonitorTask?.cancel()
        if let existing = activePlayback {
            let hash = existing.torrentHash
            let sock = existing.socketPath
            activePlayback = nil
            await IINALauncher.closePreviousSession(socketPath: sock)
            if isServerReady {
                try? await client.dropTorrent(hash: hash)
            }
            if appState.useDiskCache {
                await clearTorrServerDiskCacheDir()
            }
        }
        // на случай если окно закрылось, но процесс iina еще висит
        for app in NSRunningApplication.runningApplications(withBundleIdentifier: IINALauncher.bundleIdentifier) {
            app.terminate()
        }
        hasPendingCoreRestart = false
        if isServerReady {
            await restartServerIfIdle()
        }
        paramsAppliedNotice = true
        AppLogger.shared.info("IINA закрыта из приложения, новые параметры применены")
    }

    private func restartServerIfIdle() async {
        guard isServerReady else { return }
        if await isPlayerCurrentlyAlive() {
            hasPendingCoreRestart = true
            paramsAppliedNotice = false
            AppLogger.shared.info("Новые параметры (ядер: \(appState.cpuCoreLimit), буфер: \(appState.cacheSizeMB) МБ) применятся после закрытия плеера")
            updateServerStatusLabel()
            return
        }
        hasPendingCoreRestart = false
        metadataPollTask?.cancel()
        let procRef = self.process
        await Task.detached(priority: .utility) {
            procRef.stop()
        }.value
        isServerReady = false
        let started = await ensureServerStarted()
        if started {
            paramsAppliedNotice = true
        }
    }

    private func stopServerForIdle() {
        guard activePlayback == nil && activePlayTask == nil else { return }
        metadataPollTask?.cancel()
        serverStartTask?.cancel()
        serverStartTask = nil
        isServerReady = false
        isServerStarting = false
        updateServerStatusLabel()
        let procRef = self.process
        Task.detached(priority: .utility) {
            procRef.stop()
        }
        AppLogger.shared.info("TorrServer переведен в режим ожидания")
    }

    private func clearTorrServerDiskCacheDir() async {
        let dir = torrServerDiskCacheDir
        await Task.detached(priority: .utility) {
            if let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) {
                for f in files {
                    try? FileManager.default.removeItem(at: f)
                }
            }
        }.value
    }

    func shutdown() {
        guard !isShuttingDown else { return }
        isShuttingDown = true
        activePlayTask?.cancel()
        ipcMonitorTask?.cancel()
        metadataPollTask?.cancel()
        serverStartTask?.cancel()
        if let sock = activePlayback?.socketPath {
            MpvIPCClient(socketPath: sock).quit()
            activePlayback = nil
        }
        client.cancelAllProbes()
        client.shutdownSessions()
        store.saveImmediately(appState)
        process.stop()
        IINALauncher.cleanupStaleSockets()
    }

    func refreshTorrents(forceFetchSelected: Bool = true) async {
        guard await ensureServerStarted() else { return }
        await refreshTorrentsInternal(forceFetchSelected: forceFetchSelected)
    }

    private func refreshTorrentsInternal(forceFetchSelected: Bool) async {
        guard isServerReady else { return }
        do {
            let list = try await client.listTorrents()
            let sorted = list.sorted { ($0.timestamp ?? 0) > ($1.timestamp ?? 0) }
            let oldByHash = Dictionary(uniqueKeysWithValues: torrents.map { ($0.hash, $0) })
            let merged: [TorrentItem] = sorted.map { item in
                if !item.videoFiles.isEmpty { return item }
                if let old = oldByHash[item.hash], !old.videoFiles.isEmpty { return old }
                return item
            }
            self.torrents = merged
            self.appState.cachedTorrents = merged
            self.rebuildTabCounts()
            self.store.save(self.appState)
            await fetchMissingPosters()

            if selectedTorrentHash == nil, let first = filteredTorrents(for: activeTab).first ?? merged.first {
                selectTorrent(first.hash)
            } else if let current = selectedTorrentHash {
                let needsMeta = forceFetchSelected || (selectedTorrent?.videoFiles.isEmpty ?? true)
                if needsMeta {
                    await fetchMetadataOnce(hash: current)
                }
            }
        } catch {
            self.errorMessage = "Ошибка загрузки списка: \(error.localizedDescription)"
        }
    }

    func selectTorrent(_ hash: String) {
        detailSection = .torrent
        selectedTorrentHash = hash
        selectedDetails = torrents.first { $0.hash == hash }
        if let current = selectedDetails, current.videoFiles.isEmpty {
            if isServerReady {
                startMetadataPolling(hash: hash)
            } else if appState.lazyTorrServerStart {
                Task {
                    if await ensureServerStarted(), self.selectedTorrentHash == hash {
                        self.startMetadataPolling(hash: hash)
                    }
                }
            }
        } else {
            metadataPollTask?.cancel()
            isPollingMetadata = false
        }
    }

    // очистка названия раздачи и автозагрузка постера из shikimori
    func posterURL(for hash: String) -> URL? {
        guard let str = appState.torrentPosters[hash] else { return nil }
        return URL(string: str)
    }

    func fetchMissingPosters(forceRefresh: Bool = false) async {
        let provider = appState.metadataProvider
        for item in torrents {
            if !forceRefresh, appState.torrentPosters[item.hash] != nil { continue }
            let cleanQuery = cleanAnimeTitle(item.displayTitle)
            guard !cleanQuery.isEmpty else { continue }
            let cards = await MetadataClient.shared.searchAnime(query: cleanQuery, provider: provider)
            if let poster = cards.first?.previewURL?.absoluteString ?? cards.first?.originalURL?.absoluteString {
                appState.torrentPosters[item.hash] = poster
                store.save(appState)
            }
        }
    }

    func setMetadataProvider(_ provider: MetadataProvider) {
        appState.metadataProvider = provider
        store.save(appState)
        AppLogger.shared.info("Источник обложек и карточек: \(provider.title)")
        Task {
            await fetchMissingPosters(forceRefresh: false)
        }
    }

    func refreshAllPosters() async {
        await fetchMissingPosters(forceRefresh: true)
        AppLogger.shared.info("Обложки библиотеки обновлены через \(appState.metadataProvider.title)")
    }

    // открытие встроенного онлайн-плеера yummyanime по карточке или названию
    func openOnlinePlayer(for card: ShikimoriAnime) {
        if let yid = card.yummyId {
            detailSection = .online(animeId: yid, title: card.displayTitle, posterURL: card.originalURL)
            return
        }
        openOnlinePlayer(forTitle: card.displayTitle, posterURL: card.originalURL)
    }

    func openOnlinePlayer(forTitle rawTitle: String, posterURL: URL? = nil) {
        let clean = cleanAnimeTitle(rawTitle)
        let query = clean.isEmpty ? rawTitle : clean
        errorMessage = nil
        Task {
            if let found = await MetadataClient.shared.findYummyAnimeId(for: query) {
                detailSection = .online(animeId: found.id, title: found.title, posterURL: posterURL ?? found.posterURL)
            } else {
                errorMessage = "Не удалось найти «\(query)» на YummyAnime для онлайн-просмотра"
            }
        }
    }

    private func cleanAnimeTitle(_ raw: String) -> String {
        var s = raw
        // берем часть до скобок, слэша или квадратных скобок
        if let idx = s.firstIndex(where: { $0 == "(" || $0 == "[" || $0 == "/" || $0 == "|" }) {
            s = String(s[..<idx])
        }
        s = s.replacingOccurrences(of: #"(?i)\b(?:4k|2160p|1080p|720p|hdr|deep|дип|web-dl|webrip|uhdtvrip)\b"#, with: "", options: .regularExpression)
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // добавление или обновление закладки на конкретную серию и время
    func addBookmark(torrent: TorrentItem, file: TorrentFileStat, episodeNumber: Int, seconds: Int) {
        let item = BookmarkItem(
            torrentHash: torrent.hash,
            torrentTitle: torrent.displayTitle,
            fileId: file.id,
            episodeNumber: episodeNumber,
            positionSeconds: max(0, seconds),
            createdAt: Date()
        )
        // заменяем дубликат по тому же тайтлу и серии, чтобы не плодить копии
        appState.bookmarks.removeAll { $0.torrentHash == torrent.hash && $0.episodeNumber == episodeNumber }
        appState.bookmarks.insert(item, at: 0)
        store.save(appState)
        AppLogger.shared.info("Закладка сохранена: \(torrent.displayTitle) сер. \(episodeNumber) (\(formatMinute(seconds)))")
    }

    func removeBookmark(id: UUID) {
        appState.bookmarks.removeAll { $0.id == id }
        store.save(appState)
    }

    // сброс статуса серии или файла (убирает синее/зеленое/оранжевое выделение)
    func clearEpisodeStatus(torrentHash: String, episode: Int) {
        guard var prog = appState.progress[torrentHash] else { return }
        prog.episodeStatuses.removeValue(forKey: episode)
        prog.watchedEpisodes.remove(episode)
        prog.episodePositions.removeValue(forKey: episode)
        if prog.lastEpisodeNumber == episode {
            prog.lastEpisodeNumber = nil
            prog.lastPositionSeconds = nil
        }
        prog.updatedAt = Date()
        appState.progress[torrentHash] = prog
        rebuildTabCounts()
        store.save(appState)
    }

    func clearFileStatus(torrent: TorrentItem, file: TorrentFileStat) {
        guard var prog = appState.progress[torrent.hash] else { return }
        prog.fileStatuses.removeValue(forKey: file.id)
        prog.watchedFileIds.remove(file.id)
        prog.filePositions.removeValue(forKey: file.id)
        if file.isMultiEpisodePack {
            for ep in file.individualEpisodes {
                prog.episodeStatuses.removeValue(forKey: ep)
                prog.watchedEpisodes.remove(ep)
                prog.episodePositions.removeValue(forKey: ep)
            }
        }
        if prog.lastFileId == file.id {
            prog.lastFileId = nil
            prog.lastEpisodeNumber = nil
            prog.lastPositionSeconds = nil
        }
        prog.updatedAt = Date()
        appState.progress[torrent.hash] = prog
        rebuildTabCounts()
        store.save(appState)
    }

    // серии данного тайтла, реально отмеченные указанным статусом (из episodeStatuses и fileStatuses)
    func episodesWithStatus(_ target: WatchStatus, for hash: String) -> [Int] {
        guard let prog = appState.progress[hash] else { return [] }
        var eps = Set<Int>()
        for (ep, st) in prog.episodeStatuses where st == target {
            eps.insert(ep)
        }
        if target == .completed {
            eps.formUnion(prog.watchedEpisodes)
        }
        if let torrent = torrents.first(where: { $0.hash == hash }) {
            for file in torrent.videoFiles {
                let fStatus = prog.fileStatuses[file.id]
                let isMatch = (fStatus == target) || (target == .completed && fStatus == nil && prog.watchedFileIds.contains(file.id))
                if isMatch {
                    if file.isMultiEpisodePack {
                        eps.formUnion(file.individualEpisodes)
                    } else if let (a, _) = file.episodeRange {
                        eps.insert(a)
                    }
                }
            }
        }
        return eps.sorted()
    }

    func fetchMetadataOnce(hash: String) async {
        guard await ensureServerStarted() else { return }
        var updated = await client.fetchStreamStat(hash: hash)
        if updated == nil {
            updated = try? await client.getTorrent(hash: hash)
        }
        if let updated {
            applyUpdatedTorrent(updated)
        }
    }

    // аккуратное автообновление списка серий только пока он пустой (каждые 3с, до ~30с)
    func startMetadataPolling(hash: String) {
        metadataPollTask?.cancel()
        guard isServerReady else { return }
        isPollingMetadata = true
        metadataTimedOutHash = nil

        metadataPollTask = Task { [weak self] in
            guard let self else { return }
            AppLogger.shared.info("Автообновление метаданных старт: \(hash.prefix(8))")
            for attempt in 1...10 {
                if Task.isCancelled || self.selectedTorrentHash != hash { break }
                var updated: TorrentItem? = nil
                if attempt == 1 || attempt == 4 {
                    updated = await self.client.fetchStreamStat(hash: hash)
                }
                if updated == nil {
                    updated = try? await self.client.getTorrent(hash: hash)
                }
                if let updated {
                    self.applyUpdatedTorrent(updated)
                    if !updated.videoFiles.isEmpty {
                        AppLogger.shared.info("Метаданные получены (\(updated.videoFiles.count) файлов) на попытке \(attempt)")
                        self.isPollingMetadata = false
                        self.metadataTimedOutHash = nil
                        return
                    }
                }
                try? await Task.sleep(nanoseconds: 3_000_000_000)
            }
            if !Task.isCancelled && self.selectedTorrentHash == hash {
                self.isPollingMetadata = false
                if self.selectedTorrent?.videoFiles.isEmpty ?? true {
                    self.metadataTimedOutHash = hash
                    AppLogger.shared.warn("Метаданные не получены за 30с: \(hash.prefix(8))")
                }
            }
        }
    }

    private func applyUpdatedTorrent(_ updated: TorrentItem) {
        if selectedTorrentHash == updated.hash {
            selectedDetails = updated
        }
        if let idx = torrents.firstIndex(where: { $0.hash == updated.hash }) {
            torrents[idx] = updated
            appState.cachedTorrents = torrents
            store.save(appState)
        }
    }

    func addFromMagnet(_ rawLink: String? = nil, title: String = "") async {
        let link = (rawLink ?? magnetInput).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !link.isEmpty else { return }
        errorMessage = nil
        guard await ensureServerStarted() else {
            errorMessage = "Не удалось запустить TorrServer"
            return
        }
        AppLogger.shared.info("Добавление раздачи: \(title.isEmpty ? String(link.prefix(40)) : title)")
        do {
            let item = try await client.addTorrent(link: link, title: title)
            if rawLink == nil { magnetInput = "" }
            await refreshTorrentsInternal(forceFetchSelected: false)
            selectTorrent(item.hash)
            if selectedTorrent?.videoFiles.isEmpty ?? true {
                startMetadataPolling(hash: item.hash)
            }
        } catch {
            errorMessage = "Не удалось добавить: \(error.localizedDescription)"
            AppLogger.shared.error("Ошибка добавления раздачи: \(error.localizedDescription)")
        }
    }

    func uploadTorrentFile(url: URL) async {
        errorMessage = nil
        guard await ensureServerStarted() else {
            errorMessage = "Не удалось запустить TorrServer"
            return
        }
        AppLogger.shared.info("Загрузка .torrent файла: \(url.lastPathComponent)")
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        do {
            let item = try await client.uploadTorrentFile(fileURL: url)
            await refreshTorrentsInternal(forceFetchSelected: false)
            selectTorrent(item.hash)
            await fetchMetadataOnce(hash: item.hash)
        } catch {
            errorMessage = "Ошибка файла: \(error.localizedDescription)"
            AppLogger.shared.error("Ошибка загрузки .torrent: \(error.localizedDescription)")
        }
    }

    func removeTorrent(_ hash: String) async {
        do {
            if await ensureServerStarted() {
                try await client.removeTorrent(hash: hash)
            }
            torrents.removeAll { $0.hash == hash }
            appState.cachedTorrents = torrents
            rebuildTabCounts()
            store.save(appState)
            if selectedTorrentHash == hash {
                selectedTorrentHash = filteredTorrents(for: activeTab).first?.hash
                selectedDetails = torrents.first { $0.hash == selectedTorrentHash }
            }
        } catch {
            errorMessage = "Не удалось удалить: \(error.localizedDescription)"
        }
    }

    func dropCache(_ hash: String) async {
        guard isServerReady else { return }
        try? await client.dropTorrent(hash: hash)
        AppLogger.shared.info("RAM-кэш очищен для \(hash.prefix(8))")
    }

    // укороченный базовый запрос без номера сезона и подзаголовка
    private func simplifiedQuery(_ raw: String) -> String {
        var s = raw
        if let colon = s.firstIndex(of: ":") {
            let prefix = String(s[..<colon]).trimmingCharacters(in: .whitespacesAndNewlines)
            if prefix.count >= 5 { s = prefix }
        }
        s = s.replacingOccurrences(of: #"(?i)\s+(?:сезон\s*\d+|season\s*\d+|part\s*\d+|\d+\s*сезон|\d+)$"#, with: "", options: .regularExpression)
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // умный поиск по nnm-club, rutor, nyaa, jacred и карточкам shikimori
    func runSearch(fallbackEnglishQuery: String? = nil) async {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        isSearching = true
        errorMessage = nil
        AppLogger.shared.info("Поиск: '\(q)' (alt: '\(fallbackEnglishQuery ?? "")')")

        let baseQ = simplifiedQuery(q)
        let searchTerms = (baseQ != q && baseQ.count >= 4) ? [q, baseQ] : [q]

        let provider = appState.metadataProvider
        async let cardsTask = MetadataClient.shared.searchAnime(query: q, provider: provider)

        var collected: [SearchResult] = []
        let primaryJacRed = appState.jacredUrl
        let mirrorJacRed = appState.jacredMirrorUrl
        for term in searchTerms {
            async let nnm = client.searchNNMClub(query: term)
            async let jacredPrimary = client.searchJacRed(baseURLString: primaryJacRed, query: term)
            async let nyaa = client.searchNyaa(query: term)
            let jrResults = await jacredPrimary
            let jrFinal: [SearchResult]
            if jrResults.isEmpty && !mirrorJacRed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                jrFinal = await client.searchJacRed(baseURLString: mirrorJacRed, query: term)
            } else {
                jrFinal = jrResults
            }
            collected += await (nnm + nyaa) + jrFinal
        }

        let fetchedCards = await cardsTask

        // если по-русски нашлось мало, ищем по оригинальному/английскому названию из карточки
        let altQuery = fallbackEnglishQuery ?? fetchedCards.first?.name
        if collected.count < 3, let alt = altQuery, !alt.isEmpty, alt.lowercased() != q.lowercased() {
            let cleanAlt = simplifiedQuery(alt)
            async let nyaaAlt = client.searchNyaa(query: cleanAlt)
            async let nnmAlt = client.searchNNMClub(query: cleanAlt)
            collected += await (nyaaAlt + nnmAlt)
        }

        // дедупликация по infohash/magnet
        var seen = Set<String>()
        var unique: [SearchResult] = []
        for item in collected {
            let key = extractInfoHash(from: item.magnet) ?? item.magnet
            if seen.insert(key).inserted {
                unique.append(item)
            }
        }
        unique.sort { $0.seeders > $1.seeders }

        self.searchResults = unique
        self.animeCards = fetchedCards
        self.isSearching = false
        AppLogger.shared.info("Поиск завершен: \(unique.count) раздач, \(fetchedCards.count) карточек")
    }

    private func extractInfoHash(from magnet: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: #"(?i)btih:([a-z0-9]{32,40})"#),
              let m = regex.firstMatch(in: magnet, range: NSRange(magnet.startIndex..., in: magnet)),
              m.numberOfRanges > 1,
              let r = Range(m.range(at: 1), in: magnet) else { return nil }
        return String(magnet[r]).lowercased()
    }

    // статусы тайтла, файлов и отдельных серий
    func status(for hash: String) -> WatchStatus {
        appState.progress[hash]?.status ?? .watching
    }

    func setStatus(_ status: WatchStatus, for hash: String) {
        var prog = appState.progress[hash] ?? TorrentProgress()
        prog.status = status
        prog.updatedAt = Date()
        appState.progress[hash] = prog
        rebuildTabCounts()
        store.save(appState)
    }

    func fileStatus(torrentHash: String, fileId: Int) -> WatchStatus? {
        if let st = appState.progress[torrentHash]?.fileStatuses[fileId] {
            return st
        }
        if appState.progress[torrentHash]?.watchedFileIds.contains(fileId) == true {
            return .completed
        }
        return nil
    }

    func episodeStatus(torrentHash: String, episode: Int) -> WatchStatus? {
        if let st = appState.progress[torrentHash]?.episodeStatuses[episode] {
            return st
        }
        if appState.progress[torrentHash]?.watchedEpisodes.contains(episode) == true {
            return .completed
        }
        return nil
    }

    func setFileStatus(_ status: WatchStatus, torrentHash: String, fileId: Int) {
        var prog = appState.progress[torrentHash] ?? TorrentProgress()
        prog.fileStatuses[fileId] = status
        if status == .completed {
            prog.watchedFileIds.insert(fileId)
        } else {
            prog.watchedFileIds.remove(fileId)
        }
        if status == .watching {
            prog.lastFileId = fileId
            if prog.status == .planned { prog.status = .watching }
        }
        recalcTorrentCompletion(torrentHash: torrentHash, prog: &prog)
        prog.updatedAt = Date()
        appState.progress[torrentHash] = prog
        rebuildTabCounts()
        store.save(appState)
    }

    func setEpisodeStatus(_ status: WatchStatus, torrentHash: String, fileId: Int, episode: Int) {
        var prog = appState.progress[torrentHash] ?? TorrentProgress()
        prog.episodeStatuses[episode] = status
        if status == .completed {
            prog.watchedEpisodes.insert(episode)
        } else {
            prog.watchedEpisodes.remove(episode)
        }
        if status == .watching {
            prog.lastFileId = fileId
            prog.lastEpisodeNumber = episode
            if prog.status == .planned { prog.status = .watching }
        }
        recalcTorrentCompletion(torrentHash: torrentHash, prog: &prog)
        prog.updatedAt = Date()
        appState.progress[torrentHash] = prog
        rebuildTabCounts()
        store.save(appState)
    }

    // отметить все серии до указанной как просмотренные
    func markEpisodesUpTo(torrent: TorrentItem, targetEpisode: Int) {
        var prog = appState.progress[torrent.hash] ?? TorrentProgress()
        for file in torrent.videoFiles {
            if let (a, b) = file.episodeRange {
                if b <= targetEpisode {
                    prog.watchedFileIds.insert(file.id)
                    prog.fileStatuses[file.id] = .completed
                    for ep in a...b {
                        prog.watchedEpisodes.insert(ep)
                        prog.episodeStatuses[ep] = .completed
                    }
                } else if a <= targetEpisode {
                    for ep in a...targetEpisode {
                        prog.watchedEpisodes.insert(ep)
                        prog.episodeStatuses[ep] = .completed
                    }
                }
            }
        }
        recalcTorrentCompletion(torrentHash: torrent.hash, prog: &prog)
        prog.updatedAt = Date()
        appState.progress[torrent.hash] = prog
        rebuildTabCounts()
        store.save(appState)
    }

    // массовое применение статуса к выделенному стаку файлов и серий
    func applyBulkStatus(
        torrent: TorrentItem,
        selectedFileIds: Set<Int>,
        selectedEpisodes: Set<Int>,
        status: WatchStatus,
        alsoMoveTorrent: Bool
    ) {
        var prog = appState.progress[torrent.hash] ?? TorrentProgress()
        for fid in selectedFileIds {
            prog.fileStatuses[fid] = status
            if status == .completed {
                prog.watchedFileIds.insert(fid)
            } else {
                prog.watchedFileIds.remove(fid)
            }
            if let file = torrent.videoFiles.first(where: { $0.id == fid }), file.isMultiEpisodePack {
                for ep in file.individualEpisodes {
                    prog.episodeStatuses[ep] = status
                    if status == .completed {
                        prog.watchedEpisodes.insert(ep)
                    } else {
                        prog.watchedEpisodes.remove(ep)
                    }
                }
            }
        }
        for ep in selectedEpisodes {
            prog.episodeStatuses[ep] = status
            if status == .completed {
                prog.watchedEpisodes.insert(ep)
            } else {
                prog.watchedEpisodes.remove(ep)
            }
        }
        if alsoMoveTorrent {
            prog.status = status
        } else {
            recalcTorrentCompletion(torrentHash: torrent.hash, prog: &prog)
        }
        prog.updatedAt = Date()
        appState.progress[torrent.hash] = prog
        rebuildTabCounts()
        store.save(appState)
    }

    private func recalcTorrentCompletion(torrentHash: String, prog: inout TorrentProgress) {
        guard let t = torrents.first(where: { $0.hash == torrentHash }) ?? selectedDetails,
              !t.videoFiles.isEmpty else { return }
        let allDone = t.videoFiles.allSatisfy { file in
            if prog.watchedFileIds.contains(file.id) { return true }
            if file.isMultiEpisodePack {
                return file.individualEpisodes.allSatisfy { prog.watchedEpisodes.contains($0) }
            }
            return false
        }
        if allDone {
            prog.status = .completed
        }
    }

    func filteredTorrents(for tab: LibraryTab) -> [TorrentItem] {
        let q = librarySearch.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered = torrents.filter { item in
            let matchesTab: Bool = {
                switch tab {
                case .all:
                    return true
                case .watching:
                    return status(for: item.hash) == .watching || !episodesWithStatus(.watching, for: item.hash).isEmpty
                case .completed:
                    return status(for: item.hash) == .completed || !episodesWithStatus(.completed, for: item.hash).isEmpty || !(appState.progress[item.hash]?.watchedFileIds.isEmpty ?? true)
                case .planned:
                    return status(for: item.hash) == .planned || !episodesWithStatus(.planned, for: item.hash).isEmpty
                case .onHold:
                    return status(for: item.hash) == .onHold || !episodesWithStatus(.onHold, for: item.hash).isEmpty
                }
            }()
            let matchesQuery = q.isEmpty || item.displayTitle.lowercased().contains(q)
            return matchesTab && matchesQuery
        }

        switch appState.sortOrder {
        case .updatedAt:
            return filtered.sorted { a, b in
                let da = appState.progress[a.hash]?.updatedAt ?? Date(timeIntervalSince1970: TimeInterval(a.timestamp ?? 0))
                let db = appState.progress[b.hash]?.updatedAt ?? Date(timeIntervalSince1970: TimeInterval(b.timestamp ?? 0))
                return da > db
            }
        case .title:
            return filtered.sorted { $0.displayTitle.localizedCaseInsensitiveCompare($1.displayTitle) == .orderedAscending }
        case .rating:
            return filtered.sorted { ($0.connectedSeeders ?? 0) > ($1.connectedSeeders ?? 0) }
        case .progress:
            return filtered.sorted { torrentProgressRatio($0) > torrentProgressRatio($1) }
        }
    }

    private func torrentProgressRatio(_ item: TorrentItem) -> Double {
        let total = item.videoFiles.count
        guard total > 0 else { return 0 }
        let watched = appState.progress[item.hash]?.watchedFileIds.count ?? 0
        return Double(watched) / Double(total)
    }

    func filteredYummyEntries(for tab: LibraryTab) -> [YummyLibraryEntry] {
        let q = librarySearch.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered = appState.yummyLibrary.filter { entry in
            let matchesTab: Bool = {
                switch tab {
                case .all: return true
                case .watching: return entry.status == .watching
                case .completed: return entry.status == .completed
                case .planned: return entry.status == .planned
                case .onHold: return entry.status == .onHold
                }
            }()
            let matchesQuery = q.isEmpty
                || entry.title.lowercased().contains(q)
                || entry.originalTitle.lowercased().contains(q)
            return matchesTab && matchesQuery
        }

        switch appState.sortOrder {
        case .updatedAt:
            return filtered.sorted { $0.updatedAt > $1.updatedAt }
        case .title:
            return filtered.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        case .rating:
            return filtered.sorted { ($0.score ?? 0) > ($1.score ?? 0) }
        case .progress:
            return filtered.sorted { a, b in
                let ra = (a.totalEpisodes ?? 0) > 0 ? Double(a.watchedEpisodes) / Double(a.totalEpisodes!) : Double(a.watchedEpisodes)
                let rb = (b.totalEpisodes ?? 0) > 0 ? Double(b.watchedEpisodes) / Double(b.totalEpisodes!) : Double(b.watchedEpisodes)
                return ra > rb
            }
        }
    }

    func countForTab(_ tab: LibraryTab) -> Int {
        if let cached = tabCountsCache[tab] {
            return cached
        }
        rebuildTabCounts()
        return tabCountsCache[tab] ?? 0
    }

    // однократный пересчет счетчиков вкладок без 2600 лишних итераций при рендере
    func rebuildTabCounts() {
        let includeTorrents = appState.combineWorkspaces || appState.activeWorkspace == .torrents
        let includeYummy = appState.combineWorkspaces || appState.activeWorkspace == .yummyanime

        var counts: [LibraryTab: Int] = [
            .watching: 0,
            .completed: 0,
            .planned: 0,
            .onHold: 0,
            .all: 0
        ]

        if includeTorrents {
            counts[.all, default: 0] += torrents.count
            for t in torrents {
                let st = status(for: t.hash)
                if st == .watching || !episodesWithStatus(.watching, for: t.hash).isEmpty {
                    counts[.watching, default: 0] += 1
                }
                if st == .completed || !episodesWithStatus(.completed, for: t.hash).isEmpty || !(appState.progress[t.hash]?.watchedFileIds.isEmpty ?? true) {
                    counts[.completed, default: 0] += 1
                }
                if st == .planned || !episodesWithStatus(.planned, for: t.hash).isEmpty {
                    counts[.planned, default: 0] += 1
                }
                if st == .onHold || !episodesWithStatus(.onHold, for: t.hash).isEmpty {
                    counts[.onHold, default: 0] += 1
                }
            }
        }

        if includeYummy {
            counts[.all, default: 0] += appState.yummyLibrary.count
            for entry in appState.yummyLibrary {
                switch entry.status {
                case .watching: counts[.watching, default: 0] += 1
                case .completed: counts[.completed, default: 0] += 1
                case .planned: counts[.planned, default: 0] += 1
                case .onHold: counts[.onHold, default: 0] += 1
                }
            }
        }

        tabCountsCache = counts
    }

    private func itemHash(_ item: TorrentItem) -> String { item.hash }

    func yummyStatus(animeId: Int) -> WatchStatus? {
        appState.yummyLibrary.first(where: { $0.id == animeId })?.status
    }

    func setYummyEntry(from card: ShikimoriAnime, status: WatchStatus) {
        let entryId = card.yummyId ?? card.id
        if let idx = appState.yummyLibrary.firstIndex(where: { $0.id == entryId }) {
            appState.yummyLibrary[idx].status = status
            appState.yummyLibrary[idx].updatedAt = Date()
        } else {
            let entry = YummyLibraryEntry(
                id: entryId,
                title: card.displayTitle,
                originalTitle: card.name,
                posterURL: card.previewURL?.absoluteString ?? card.originalURL?.absoluteString,
                score: card.score.flatMap { Double($0) },
                year: card.yearText,
                status: status,
                watchedEpisodes: 0,
                totalEpisodes: card.episodes,
                updatedAt: Date()
            )
            appState.yummyLibrary.insert(entry, at: 0)
        }
        rebuildTabCounts()
        store.save(appState)
        if appState.yummyProfile.mode == .token, let token = appState.yummyProfile.accessToken, !token.isEmpty {
            Task { await MetadataClient.shared.pushYummyStatus(animeId: entryId, status: status, token: token) }
        }
    }

    func setYummyStatus(_ status: WatchStatus, animeId: Int) {
        if let idx = appState.yummyLibrary.firstIndex(where: { $0.id == animeId }) {
            appState.yummyLibrary[idx].status = status
            appState.yummyLibrary[idx].updatedAt = Date()
            rebuildTabCounts()
            store.save(appState)
            if appState.yummyProfile.mode == .token, let token = appState.yummyProfile.accessToken, !token.isEmpty {
                Task { await MetadataClient.shared.pushYummyStatus(animeId: animeId, status: status, token: token) }
            }
        }
    }

    // подключение публичного профиля yummyanime без пароля (по нику или id)
    func connectYummyPublic(identifier: String) async {
        isSyncingYummy = true
        yummyAuthError = nil
        do {
            let info = try await MetadataClient.shared.fetchYummyPublicProfile(identifier: identifier)
            appState.yummyProfile = YummyProfile(
                mode: .publicProfile,
                userId: info.id,
                nickname: info.nickname,
                avatarURL: info.avatarURL,
                accessToken: nil,
                lastSyncAt: nil
            )
            store.save(appState)
            AppLogger.shared.info("Подключен публичный профиль YummyAnime: \(info.nickname) (id=\(info.id))")
            await syncYummyLists()
        } catch {
            yummyAuthError = error.localizedDescription
            AppLogger.shared.warn("Ошибка подключения YummyAnime: \(error.localizedDescription)")
        }
        isSyncingYummy = false
    }

    // подключение аккаунта yummyanime по токену (двусторонняя синхронизация)
    func connectYummyToken(_ rawToken: String) async {
        let token = rawToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else {
            yummyAuthError = "Вставь токен доступа"
            return
        }
        isSyncingYummy = true
        yummyAuthError = nil
        do {
            let info = try await MetadataClient.shared.fetchYummyMyProfile(token: token)
            appState.yummyProfile = YummyProfile(
                mode: .token,
                userId: info.id,
                nickname: info.nickname,
                avatarURL: info.avatarURL,
                accessToken: token,
                lastSyncAt: nil
            )
            store.save(appState)
            AppLogger.shared.info("Выполнен вход по токену YummyAnime: \(info.nickname) (id=\(info.id))")
            await syncYummyLists()
        } catch {
            yummyAuthError = error.localizedDescription
            AppLogger.shared.warn("Ошибка входа по токену YummyAnime: \(error.localizedDescription)")
        }
        isSyncingYummy = false
    }

    // вход в аккаунт yummyanime по логину и паролю
    func connectYummyLogin(login: String, password: String) async {
        let cleanLogin = login.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanLogin.isEmpty, !password.isEmpty else {
            yummyAuthError = "Введи логин и пароль"
            return
        }
        isSyncingYummy = true
        yummyAuthError = nil
        do {
            let token = try await MetadataClient.shared.loginYummy(login: cleanLogin, password: password)
            await connectYummyToken(token)
        } catch {
            yummyAuthError = error.localizedDescription
            AppLogger.shared.warn("Ошибка входа YummyAnime: \(error.localizedDescription)")
            isSyncingYummy = false
        }
    }

    // синхронизация списков из профиля yummyanime в пространство yummyanime
    func syncYummyLists() async {
        guard appState.yummyProfile.isConnected else { return }
        isSyncingYummy = true
        yummyAuthError = nil
        do {
            let remote = try await MetadataClient.shared.fetchYummyLists(
                userId: appState.yummyProfile.userId,
                token: appState.yummyProfile.accessToken
            )
            var byId = Dictionary(uniqueKeysWithValues: appState.yummyLibrary.map { ($0.id, $0) })
            for item in remote {
                byId[item.id] = item
            }
            appState.yummyLibrary = Array(byId.values).sorted { $0.updatedAt > $1.updatedAt }
            appState.yummyProfile.lastSyncAt = Date()
            rebuildTabCounts()
            store.save(appState)
            AppLogger.shared.info("Синхронизация YummyAnime: загружено \(remote.count) тайтлов")
        } catch {
            yummyAuthError = error.localizedDescription
            AppLogger.shared.warn("Ошибка синхронизации YummyAnime: \(error.localizedDescription)")
        }
        isSyncingYummy = false
    }

    func disconnectYummyProfile() {
        appState.yummyProfile = YummyProfile()
        yummyAuthError = nil
        store.save(appState)
        AppLogger.shared.info("Профиль YummyAnime отключен")
    }

    func removeYummyEntry(animeId: Int) {
        appState.yummyLibrary.removeAll { $0.id == animeId }
        appState.plannedAnimes.removeAll { $0.id == animeId }
        rebuildTabCounts()
        store.save(appState)
    }

    func isPlanned(animeId: Int) -> Bool {
        yummyStatus(animeId: animeId) == .planned || appState.plannedAnimes.contains { $0.id == animeId }
    }

    func togglePlan(anime: ShikimoriAnime) {
        let entryId = anime.yummyId ?? anime.id
        if yummyStatus(animeId: entryId) == .planned {
            removeYummyEntry(animeId: entryId)
        } else {
            setYummyEntry(from: anime, status: .planned)
        }
    }

    func removePlan(id: Int) {
        removeYummyEntry(animeId: id)
    }

    func durationKey(hash: String, fileId: Int) -> String {
        "\(hash)_\(fileId)"
    }

    func cachedDuration(hash: String, fileId: Int) -> Double? {
        appState.fileDurations[durationKey(hash: hash, fileId: fileId)]
    }

    func savedPosition(torrentHash: String, fileId: Int, episode: Int?) -> Int? {
        if let ep = episode {
            guard let sec = appState.progress[torrentHash]?.episodePositions[ep], sec > 5 else {
                return nil
            }
            // для склеек проверяем, что сохраненная позиция реально попадает в интервал этой серии
            if let torrent = torrents.first(where: { $0.hash == torrentHash }) ?? selectedDetails,
               let file = torrent.videoFiles.first(where: { $0.id == fileId }),
               file.isMultiEpisodePack {
                let dur = cachedDuration(hash: torrentHash, fileId: fileId)
                if !isPositionValid(sec, forEpisode: ep, in: file, totalDuration: dur) {
                    return nil
                }
            }
            return sec
        }
        if let sec = appState.progress[torrentHash]?.filePositions[fileId], sec > 5 {
            return sec
        }
        return nil
    }

    func probeFileDuration(hash: String, fileId: Int) async {
        let key = durationKey(hash: hash, fileId: fileId)
        guard probingFileKey != key else { return }
        guard await ensureServerStarted() else { return }
        probingFileKey = key
        AppLogger.shared.info("ffprobe таймкодов: hash=\(hash.prefix(8)) fileId=\(fileId)")
        if let dur = await client.probeDurationSeconds(hash: hash, fileId: fileId), dur > 60 {
            appState.fileDurations[key] = dur
            store.save(appState)
            AppLogger.shared.info("ffprobe успешно: \(Int(dur / 60)) мин")
        } else {
            AppLogger.shared.warn("ffprobe не получил длительность")
        }
        if probingFileKey == key { probingFileKey = nil }
    }

    // прогрев буфера и запуск строго одного окна iina без плодящихся процессов
    func playEpisode(
        torrentHash: String,
        file: TorrentFileStat,
        torrentTitle: String = "",
        episodeNumber: Int? = nil,
        startSeconds: Int? = nil
    ) {
        // игнорируем повторные клики по той же серии, пока она уже запускается
        if loadingFileId == file.id && loadingEpisodeNumber == episodeNumber {
            return
        }

        guard let url = client.streamURL(hash: torrentHash, file: file) else {
            errorMessage = "Не удалось собрать ссылку на поток"
            return
        }

        activePlayTask?.cancel()
        errorMessage = nil
        loadingFileId = file.id
        loadingEpisodeNumber = episodeNumber

        let targetStart = startSeconds ?? savedPosition(torrentHash: torrentHash, fileId: file.id, episode: episodeNumber)
        let label = episodeNumber.map { "Серия \($0)" } ?? (file.episodeLabel ?? file.fileName)
        let mediaTitle = torrentTitle.isEmpty ? label : "\(label) - \(torrentTitle)"
        let currentMode = appState.performanceMode
        let currentCores = appState.cpuCoreLimit

        activePlayTask = Task { [weak self] in
            guard let self else { return }
            defer {
                if self.loadingFileId == file.id && self.loadingEpisodeNumber == episodeNumber {
                    self.loadingFileId = nil
                    self.loadingEpisodeNumber = nil
                }
                self.activePlayTask = nil
            }

            guard await self.ensureServerStarted() else {
                self.errorMessage = "Не удалось запустить TorrServer"
                return
            }
            if Task.isCancelled { return }

            // проверяем, жива ли уже открытая нами iina (включая фазу старта до 6с)
            if let existing = self.activePlayback {
                var alive = await Task.detached(priority: .utility) {
                    MpvIPCClient(socketPath: existing.socketPath).isAlive()
                }.value
                let recentlyLaunched = Date().timeIntervalSince(existing.startedAt) < 6.0

                // если iina только стартует и еще не создала сокет - не плодим второй процесс
                if !alive && recentlyLaunched {
                    let sameMedia = (existing.torrentHash == torrentHash && existing.fileId == file.id)
                    let sameSettings = (existing.mode == currentMode && existing.cores == currentCores)
                    if sameMedia && sameSettings {
                        IINALauncher.activateRunningApp()
                        AppLogger.shared.info("IINA еще запускается на этом файле - повторный клик проигнорирован")
                        return
                    }
                    // для другой серии ждем до 3.5с появления сокета, чтобы переключить без второго окна
                    let waitDeadline = Date().addingTimeInterval(3.5)
                    while Date() < waitDeadline && !Task.isCancelled {
                        try? await Task.sleep(nanoseconds: 250_000_000)
                        alive = await Task.detached(priority: .utility) {
                            MpvIPCClient(socketPath: existing.socketPath).isAlive()
                        }.value
                        if alive { break }
                    }
                }
                if Task.isCancelled { return }

                if alive {
                    let sameMedia = (existing.torrentHash == torrentHash && existing.fileId == file.id)
                    let sameSettings = (existing.mode == currentMode && existing.cores == currentCores)

                    if sameMedia && sameSettings {
                        // та же раздача уже играет в iina - просто переводим фокус и при нужде перематываем
                        let explicitSeek = startSeconds ?? (existing.episodeNumber != episodeNumber ? targetStart : nil)
                        if let seekTo = explicitSeek, seekTo >= 0 {
                            let sock = existing.socketPath
                            await Task.detached(priority: .utility) {
                                MpvIPCClient(socketPath: sock).seek(to: seekTo)
                            }.value
                        }
                        self.activePlayback = ActivePlaybackSession(
                            socketPath: existing.socketPath,
                            torrentHash: torrentHash,
                            fileId: file.id,
                            episodeNumber: episodeNumber,
                            mode: currentMode,
                            cores: currentCores,
                            startedAt: existing.startedAt
                        )
                        IINALauncher.activateRunningApp()
                        AppLogger.shared.info("IINA уже открыта на этом файле - переведен фокус без дубля")
                        return
                    }

                    if sameSettings {
                        // другая серия в том же режиме - переключаем файл прямо в открытом окне iina через ipc
                        await self.client.preload(hash: torrentHash, fileId: file.id)
                        if Task.isCancelled { return }

                        let sock = existing.socketPath
                        let switched = await Task.detached(priority: .utility) {
                            let ipc = MpvIPCClient(socketPath: sock)
                            ipc.setProperty("force-media-title", value: mediaTitle)
                            return ipc.loadFile(url: url.absoluteString)
                        }.value

                        if switched {
                            try? await Task.sleep(nanoseconds: 600_000_000)
                            if Task.isCancelled { return }
                            self.activePlayback = ActivePlaybackSession(
                                socketPath: sock,
                                torrentHash: torrentHash,
                                fileId: file.id,
                                episodeNumber: episodeNumber,
                                mode: currentMode,
                                cores: currentCores,
                                startedAt: Date()
                            )
                            IINALauncher.activateRunningApp()
                            AppLogger.shared.info("IINA переключена через IPC без нового окна: fileId=\(file.id)")
                            self.startMpvMonitor(
                                socketPath: sock,
                                torrentHash: torrentHash,
                                file: file,
                                episodeNumber: episodeNumber,
                                targetStartSeconds: targetStart
                            )
                            return
                        }
                    }

                    // настройки изменились или ipc не переключил файл - закрываем старую сессию перед открытием новой
                    self.ipcMonitorTask?.cancel()
                    await IINALauncher.closePreviousSession(socketPath: existing.socketPath)
                    self.activePlayback = nil
                } else {
                    self.activePlayback = nil
                }
            }

            if Task.isCancelled { return }
            await self.client.preload(hash: torrentHash, fileId: file.id)
            if Task.isCancelled { return }

            do {
                let socketPath = try IINALauncher.open(
                    streamURL: url,
                    title: mediaTitle,
                    startSeconds: targetStart,
                    performanceMode: currentMode,
                    cpuCores: currentCores
                )
                self.activePlayback = ActivePlaybackSession(
                    socketPath: socketPath,
                    torrentHash: torrentHash,
                    fileId: file.id,
                    episodeNumber: episodeNumber,
                    mode: currentMode,
                    cores: currentCores,
                    startedAt: Date()
                )
                self.startMpvMonitor(
                    socketPath: socketPath,
                    torrentHash: torrentHash,
                    file: file,
                    episodeNumber: episodeNumber,
                    targetStartSeconds: targetStart
                )
            } catch {
                self.errorMessage = error.localizedDescription
                AppLogger.shared.error("Ошибка запуска IINA: \(error.localizedDescription)")
            }
        }
    }

    private func markStartedWatching(torrentHash: String, fileId: Int, episodeNumber: Int?, startSeconds: Int?) {
        var prog = appState.progress[torrentHash] ?? TorrentProgress()
        prog.lastFileId = fileId
        if let ep = episodeNumber {
            prog.lastEpisodeNumber = ep
            // в одном аниме оставляем только одну активную серию в статусе Смотрю
            for (otherEp, st) in prog.episodeStatuses where otherEp != ep && st == .watching {
                prog.episodeStatuses.removeValue(forKey: otherEp)
            }
            if prog.episodeStatuses[ep] != .completed {
                prog.episodeStatuses[ep] = .watching
            }
        } else if prog.fileStatuses[fileId] != .completed {
            prog.fileStatuses[fileId] = .watching
        }
        if let s = startSeconds {
            prog.lastPositionSeconds = s
        }
        if prog.status == .planned {
            prog.status = .watching
        }
        prog.updatedAt = Date()
        appState.progress[torrentHash] = prog
        rebuildTabCounts()
        store.save(appState)
    }

    // чтение позиции из iina через уникальный сокет: авто-трекинг серий в 2-3 часовых склейках
    private func startMpvMonitor(
        socketPath: String,
        torrentHash: String,
        file: TorrentFileStat,
        episodeNumber: Int?,
        targetStartSeconds: Int?
    ) {
        ipcMonitorTask?.cancel()
        ipcMonitorTask = Task.detached(priority: .utility) { [weak self] in
            let ipc = MpvIPCClient(socketPath: socketPath)
            var connected = false
            // ждем реального старта воспроизведения до 60 сек (для 4k под vpn)
            for _ in 0..<120 {
                if Task.isCancelled { return }
                if ipc.isSocketPresent, let p = ipc.getDoubleProperty("time-pos"), p >= 0 {
                    connected = true
                    break
                }
                try? await Task.sleep(nanoseconds: 500_000_000)
            }
            guard connected else {
                AppLogger.shared.warn("IINA не начала воспроизведение за 60с (таймаут или закрыта)")
                return
            }

            AppLogger.shared.info("IINA воспроизведение подтверждено")

            // гарантированная перемотка, если iina стартовала с нуля вместо нужной минуты
            if let target = targetStartSeconds, target > 5 {
                if let current = ipc.getDoubleProperty("time-pos"), abs(current - Double(target)) > 8 {
                    AppLogger.shared.info("IPC seek -> \(target)s (было \(Int(current))s)")
                    ipc.seek(to: target)
                    try? await Task.sleep(nanoseconds: 1_500_000_000)
                }
            }

            let initialDur = ipc.getDoubleProperty("duration")
            if let dur = initialDur, dur > 60 {
                await self?.saveMeasuredDuration(hash: torrentHash, fileId: file.id, duration: dur)
            }

            let firstPos = ipc.getDoubleProperty("time-pos") ?? Double(targetStartSeconds ?? 0)
            let startEp: Int? = file.isMultiEpisodePack
                ? (episodeNumber ?? file.episodeForPosition(firstPos, totalDuration: initialDur))
                : episodeNumber

            await self?.markStartedWatching(
                torrentHash: torrentHash,
                fileId: file.id,
                episodeNumber: startEp,
                startSeconds: Int(firstPos)
            )

            var sessionStartEp = startEp
            var playedSeconds: Double = 0
            var lastPos: Double = firstPos
            var lastReportedPos: Double = firstPos
            var lastUIUpdateAt = Date()
            var missCount = 0

            while !Task.isCancelled {
                let pollSecs = await self?.appState.performanceMode.ipcPollIntervalSeconds ?? 8
                try? await Task.sleep(nanoseconds: pollSecs * 1_000_000_000)
                if Task.isCancelled { break }
                guard ipc.isSocketPresent, let pos = ipc.getDoubleProperty("time-pos") else {
                    missCount += 1
                    if !ipc.isSocketPresent || missCount >= 2 {
                        AppLogger.shared.info("IINA закрыта, трекинг остановлен на \(Int(lastPos))s")
                        await self?.handlePlaybackClosed(socketPath: socketPath, torrentHash: torrentHash)
                        break
                    }
                    continue
                }
                missCount = 0

                let delta = pos - lastPos
                if delta > 0 && delta < 30 {
                    playedSeconds += delta
                }
                lastPos = pos

                // на паузе не трогаем published-состояние и не гоняем запись на диск
                if abs(pos - lastReportedPos) < 2.0 {
                    continue
                }

                // когда окно свернуто или позади полноэкранной iina, обновляем секунды реже (раз в 24с)
                let appActive = await MainActor.run { NSApp.isActive }
                if !appActive && Date().timeIntervalSince(lastUIUpdateAt) < 24 {
                    continue
                }
                lastReportedPos = pos
                lastUIUpdateAt = Date()

                let dur = ipc.getDoubleProperty("duration") ?? initialDur
                if file.isMultiEpisodePack, let activeEp = file.episodeForPosition(pos, totalDuration: dur) {
                    if sessionStartEp == nil { sessionStartEp = activeEp }
                    await self?.handleMultiEpisodeLivePosition(
                        torrentHash: torrentHash,
                        file: file,
                        sessionStartEp: sessionStartEp ?? activeEp,
                        currentEp: activeEp,
                        position: pos,
                        duration: dur,
                        playedSeconds: playedSeconds
                    )
                } else {
                    await self?.handleSingleFileLivePosition(
                        torrentHash: torrentHash,
                        file: file,
                        episodeNumber: episodeNumber,
                        position: pos,
                        duration: dur,
                        playedSeconds: playedSeconds
                    )
                }
            }
            if !Task.isCancelled {
                try? FileManager.default.removeItem(atPath: socketPath)
            }
        }
    }

    private func handlePlaybackClosed(socketPath: String, torrentHash: String) async {
        guard activePlayback?.socketPath == socketPath else { return }
        activePlayback = nil
        if hasUnsavedProgress {
            store.save(appState)
            hasUnsavedProgress = false
            lastDiskSaveAt = Date()
        }
        // после закрытия плеера сразу сбрасываем буфер и пиры этого торрента
        if isServerReady {
            try? await client.dropTorrent(hash: torrentHash)
            AppLogger.shared.info("Буфер и пиры сброшены после закрытия IINA")
        }
        if appState.useDiskCache {
            await clearTorrServerDiskCacheDir()
        }
        let hadPending = hasPendingCoreRestart
        hasPendingCoreRestart = false
        // при ленивом старте через короткую паузу усыпляем torrserver обратно в 0% cpu
        if appState.lazyTorrServerStart {
            if hadPending {
                paramsAppliedNotice = true
            }
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            if activePlayback == nil && activePlayTask == nil && appState.lazyTorrServerStart {
                stopServerForIdle()
            }
            return
        }
        // если пользователь успел поменять ядра, режим или буфер во время просмотра - применяем сейчас
        let needsRestart = process.activeCpuCores != appState.cpuCoreLimit
            || process.activeMode != appState.performanceMode
            || abs(process.activeCacheSizeMB - appState.cacheSizeMB) >= 128
        if isServerReady && (hadPending || needsRestart) {
            await restartServerIfIdle()
        } else if hadPending {
            paramsAppliedNotice = true
        }
    }

    private func saveProgressThrottled(forceDisk: Bool) {
        let now = Date()
        if forceDisk || now.timeIntervalSince(lastDiskSaveAt) >= 45 {
            store.save(appState)
            lastDiskSaveAt = now
            hasUnsavedProgress = false
        } else {
            hasUnsavedProgress = true
        }
    }

    private func saveMeasuredDuration(hash: String, fileId: Int, duration: Double) {
        let key = durationKey(hash: hash, fileId: fileId)
        if appState.fileDurations[key] == nil {
            appState.fileDurations[key] = duration
            store.save(appState)
        }
    }

    // автоотслеживание серий внутри 2-3 часовой склейки: пройденные -> Просмотрено, текущая -> Смотрю
    private func handleMultiEpisodeLivePosition(
        torrentHash: String,
        file: TorrentFileStat,
        sessionStartEp: Int,
        currentEp: Int,
        position: Double,
        duration: Double?,
        playedSeconds: Double
    ) {
        let posInt = Int(position)
        let totalDur = duration ?? cachedDuration(hash: torrentHash, fileId: file.id)
        var prog = appState.progress[torrentHash] ?? TorrentProgress()

        let prevEp = prog.lastEpisodeNumber
        let prevCompleted = prog.watchedEpisodes.count

        prog.lastFileId = file.id
        prog.lastEpisodeNumber = currentEp
        prog.lastPositionSeconds = posInt
        prog.filePositions[file.id] = posInt
        prog.episodePositions[currentEp] = posInt

        // если реально смотрели (не мгновенный скачок при старте) и перешли в следующие серии склейки
        if playedSeconds >= 20 && currentEp > sessionStartEp {
            for doneEp in sessionStartEp..<currentEp {
                prog.watchedEpisodes.insert(doneEp)
                prog.episodeStatuses[doneEp] = .completed
            }
        }

        // снимаем старый статус Смотрю с других серий, чтобы активной была только текущая
        for (otherEp, st) in prog.episodeStatuses where otherEp != currentEp && st == .watching {
            prog.episodeStatuses.removeValue(forKey: otherEp)
        }

        // проверка окончания текущей серии внутри склейки
        let nextStart = file.estimatedStartSeconds(forEpisode: currentEp + 1, totalDuration: totalDur)
        let endBoundary: Double = nextStart > 0 ? Double(nextStart) : (totalDur ?? 0)
        if playedSeconds >= 30, endBoundary > 180, position >= endBoundary - 90 {
            prog.watchedEpisodes.insert(currentEp)
            prog.episodeStatuses[currentEp] = .completed
        } else if prog.episodeStatuses[currentEp] != .completed {
            prog.episodeStatuses[currentEp] = .watching
        }

        // если все серии склейки просмотрены - отмечаем и сам файл
        if file.individualEpisodes.allSatisfy({ prog.watchedEpisodes.contains($0) }) {
            prog.watchedFileIds.insert(file.id)
            prog.fileStatuses[file.id] = .completed
        }

        let importantChange = (prevEp != currentEp) || (prog.watchedEpisodes.count != prevCompleted)
        if importantChange {
            recalcTorrentCompletion(torrentHash: torrentHash, prog: &prog)
        }
        prog.updatedAt = Date()
        appState.progress[torrentHash] = prog
        if importantChange {
            rebuildTabCounts()
        }
        saveProgressThrottled(forceDisk: importantChange)
    }

    private func handleSingleFileLivePosition(
        torrentHash: String,
        file: TorrentFileStat,
        episodeNumber: Int?,
        position: Double,
        duration: Double?,
        playedSeconds: Double
    ) {
        let posInt = Int(position)
        var prog = appState.progress[torrentHash] ?? TorrentProgress()
        let prevCompleted = prog.watchedFileIds.count

        prog.lastFileId = file.id
        prog.lastPositionSeconds = posInt
        prog.filePositions[file.id] = posInt
        if let ep = episodeNumber {
            prog.lastEpisodeNumber = ep
            prog.episodePositions[ep] = posInt
        }

        if playedSeconds >= 25, let dur = duration, dur > 180, position >= dur - 120 {
            prog.watchedFileIds.insert(file.id)
            prog.fileStatuses[file.id] = .completed
            if let ep = episodeNumber {
                prog.watchedEpisodes.insert(ep)
                prog.episodeStatuses[ep] = .completed
            }
        }

        let importantChange = (prog.watchedFileIds.count != prevCompleted)
        if importantChange {
            recalcTorrentCompletion(torrentHash: torrentHash, prog: &prog)
        }
        prog.updatedAt = Date()
        appState.progress[torrentHash] = prog
        if importantChange {
            rebuildTabCounts()
        }
        saveProgressThrottled(forceDisk: importantChange)
    }

    func toggleWatched(torrentHash: String, fileId: Int) {
        let currentlyDone = isWatched(torrentHash: torrentHash, fileId: fileId)
        setFileStatus(currentlyDone ? .watching : .completed, torrentHash: torrentHash, fileId: fileId)
    }

    func isWatched(torrentHash: String, fileId: Int) -> Bool {
        fileStatus(torrentHash: torrentHash, fileId: fileId) == .completed
    }

    func isEpisodeWatched(torrentHash: String, episode: Int) -> Bool {
        episodeStatus(torrentHash: torrentHash, episode: episode) == .completed
    }

    func lastFileId(torrentHash: String) -> Int? {
        appState.progress[torrentHash]?.lastFileId
    }

    func lastEpisodeNumber(torrentHash: String) -> Int? {
        appState.progress[torrentHash]?.lastEpisodeNumber
    }

    // настройки темы, вкладок и сервера
    func setThemeMode(_ mode: AppThemeMode) {
        appState.themeMode = mode
        store.save(appState)
        applySystemAppearance(mode)
    }

    func setShowAllTab(_ show: Bool) {
        appState.showAllTab = show
        if !show && activeTab == .all {
            activeTab = .watching
        }
        store.save(appState)
    }

    func updateServerSettings(jacredUrl: String, jacredMirrorUrl: String? = nil, cacheSizeMB: Int) async {
        let clampedCache = RamBufferPolicy.clamped(cacheSizeMB)
        appState.jacredUrl = jacredUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        if let mirror = jacredMirrorUrl {
            appState.jacredMirrorUrl = mirror.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        appState.cacheSizeMB = clampedCache
        store.save(appState)
        if isServerReady {
            try? await client.configureRamCache(
                cacheSizeMB: clampedCache,
                performanceMode: appState.performanceMode,
                useDiskCache: appState.useDiskCache,
                diskCachePath: torrServerDiskCacheDir.path,
                downloadRateLimitMB: appState.downloadRateLimitMB
            )
            updateServerStatusLabel()
            if clampedCache > process.activeCacheSizeMB + 128 {
                await restartServerIfIdle()
            }
        }
    }

    func setUseDiskCache(_ enabled: Bool) {
        appState.useDiskCache = enabled
        store.save(appState)
        AppLogger.shared.info("Буфер TorrServer на диске: \(enabled ? "включен" : "выключен")")
        if enabled {
            try? FileManager.default.createDirectory(at: torrServerDiskCacheDir, withIntermediateDirectories: true)
        } else {
            Task { await clearTorrServerDiskCacheDir() }
        }
        if isServerReady {
            updateServerStatusLabel()
            Task {
                try? await client.configureRamCache(
                    cacheSizeMB: appState.cacheSizeMB,
                    performanceMode: appState.performanceMode,
                    useDiskCache: enabled,
                    diskCachePath: torrServerDiskCacheDir.path,
                    downloadRateLimitMB: appState.downloadRateLimitMB
                )
            }
        }
    }

    func setAutoCheckUpdates(_ enabled: Bool) {
        appState.autoCheckUpdates = enabled
        store.save(appState)
        AppLogger.shared.info("Автопроверка обновлений: \(enabled ? "включена" : "выключена")")
    }

    // выбор пресета: автоматически двигает ползунки ядер и скорости на значения пресета
    func setPerformanceMode(_ mode: PerformanceMode) {
        let targetCores = CpuCorePolicy.presetCores(for: mode)
        let targetRate = DownloadRatePolicy.presetLimitMB(for: mode)
        let changed = (appState.performanceMode != mode)
            || appState.isManualCpuMode
            || appState.isManualRateLimit
            || (appState.cpuCoreLimit != targetCores)
            || (appState.downloadRateLimitMB != targetRate)
        guard changed else { return }

        appState.performanceMode = mode
        appState.lightweightMode = mode.isLowPower
        appState.isManualCpuMode = false
        appState.cpuCoreLimit = targetCores
        appState.isManualRateLimit = false
        appState.downloadRateLimitMB = targetRate
        store.save(appState)
        AppLogger.shared.info("Режим охлаждения: \(mode.title) (ядер: \(targetCores), лимит: \(DownloadRatePolicy.label(for: targetRate)))")

        if isServerReady {
            process.applyLiveQoS(mode: mode)
            updateServerStatusLabel()
            Task {
                try? await client.configureRamCache(
                    cacheSizeMB: appState.cacheSizeMB,
                    performanceMode: mode,
                    useDiskCache: appState.useDiskCache,
                    diskCachePath: torrServerDiskCacheDir.path,
                    downloadRateLimitMB: targetRate
                )
                if process.activeCpuCores != targetCores {
                    await restartServerIfIdle()
                } else {
                    hasPendingCoreRestart = false
                    paramsAppliedNotice = true
                }
            }
        } else {
            hasPendingCoreRestart = false
            paramsAppliedNotice = true
        }
    }

    // ручной выбор ядер ползунком: снимает выделение с кнопок и подбирает профиль по диапазону ядер
    func setCpuCoreLimitManual(_ cores: Int) {
        let clamped = CpuCorePolicy.clamped(cores)
        let effectiveMode = CpuCorePolicy.effectiveMode(for: clamped)
        appState.cpuCoreLimit = clamped
        appState.isManualCpuMode = true
        appState.performanceMode = effectiveMode
        appState.lightweightMode = effectiveMode.isLowPower
        store.save(appState)
        AppLogger.shared.info("Ручная настройка CPU: \(clamped) из \(CpuCorePolicy.totalCores)")

        if isServerReady {
            process.applyLiveQoS(mode: effectiveMode)
            updateServerStatusLabel()
            Task {
                try? await client.configureRamCache(
                    cacheSizeMB: appState.cacheSizeMB,
                    performanceMode: effectiveMode,
                    useDiskCache: appState.useDiskCache,
                    diskCachePath: torrServerDiskCacheDir.path,
                    downloadRateLimitMB: appState.downloadRateLimitMB
                )
                if process.activeCpuCores != clamped {
                    await restartServerIfIdle()
                } else {
                    hasPendingCoreRestart = false
                    paramsAppliedNotice = true
                }
            }
        } else {
            hasPendingCoreRestart = false
            paramsAppliedNotice = true
        }
    }

    // ручная настройка лимита скорости канала (применяется сразу без перезапуска)
    func setDownloadRateLimitManual(_ limitMB: Int) {
        let normalized = limitMB <= 0 ? 0 : DownloadRatePolicy.clampedFinite(limitMB)
        appState.downloadRateLimitMB = normalized
        appState.isManualRateLimit = true
        store.save(appState)
        AppLogger.shared.info("Ручной лимит скорости: \(DownloadRatePolicy.label(for: normalized))")

        if isServerReady {
            Task {
                try? await client.configureRamCache(
                    cacheSizeMB: appState.cacheSizeMB,
                    performanceMode: appState.performanceMode,
                    useDiskCache: appState.useDiskCache,
                    diskCachePath: torrServerDiskCacheDir.path,
                    downloadRateLimitMB: normalized
                )
            }
        }
    }

    func setLazyTorrServerStart(_ enabled: Bool) {
        appState.lazyTorrServerStart = enabled
        store.save(appState)
        AppLogger.shared.info("Ленивый старт TorrServer: \(enabled ? "включен" : "выключен")")
        if enabled {
            if isServerReady {
                stopServerForIdle()
            } else {
                updateServerStatusLabel()
            }
        } else if !isServerReady {
            Task {
                _ = await ensureServerStarted()
            }
        }
    }

    func selectIcon(_ iconId: String) {
        appState.selectedIconId = iconId
        store.save(appState)
        IconManager.apply(iconId: iconId, persistToBundle: true)
    }

    // фоновый подсчет кэша приложения (без блокировки главного потока)
    func calculateAppCacheSize() {
        let bundleId = Bundle.main.bundleIdentifier ?? "local.alex.AnimeStream"
        let diskCacheDir = torrServerDiskCacheDir
        Task.detached(priority: .utility) { [weak self] in
            let urlCacheBytes = Int64(URLCache.shared.currentDiskUsage + URLCache.shared.currentMemoryUsage)
            let cachesDir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
                .appendingPathComponent(bundleId)
            let diskBytes = cachesDir.map { Self.directorySize(url: $0) } ?? 0
            let postersBytes = PosterCache.shared.diskCacheSizeBytes()
            let torrDiskBytes = Self.directorySize(url: diskCacheDir)
            let total = urlCacheBytes + diskBytes + postersBytes + torrDiskBytes
            let formatted = ByteCountFormatter.string(fromByteCount: total, countStyle: .file)
            await MainActor.run { [weak self] in
                self?.cacheSizeText = formatted
            }
        }
    }

    // безопасная очистка кэша - обложки, HTTP-кэш, дисковый и RAM-буфер чистятся, прогресс сохраняется
    func clearAppCache() async {
        URLCache.shared.removeAllCachedResponses()
        PosterCache.shared.clearCache()
        await clearTorrServerDiskCacheDir()
        if let cachesDir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent(Bundle.main.bundleIdentifier ?? "local.alex.AnimeStream") {
            try? FileManager.default.removeItem(at: cachesDir)
        }
        if isServerReady {
            for t in torrents {
                try? await client.dropTorrent(hash: t.hash)
            }
        }
        calculateAppCacheSize()
        AppLogger.shared.info("Кэш приложения, буфера и обложек очищен")
    }

    private nonisolated static func directorySize(url: URL) -> Int64 {
        guard let enumerator = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey]) else {
            return 0
        }
        var total: Int64 = 0
        for case let fileURL as URL in enumerator {
            if let size = try? fileURL.resourceValues(forKeys: [.fileSizeKey]).fileSize {
                total += Int64(size)
            }
        }
        return total
    }

    // экспорт в markdown и резервные копии json
    func exportHistoryMarkdown() {
        if let url = ExportManager.saveMarkdown(state: appState, torrents: torrents) {
            AppLogger.shared.info("Экспорт .md: \(url.lastPathComponent)")
        }
    }

    func exportBackupJSON() {
        if let url = ExportManager.exportBackup(state: appState) {
            AppLogger.shared.info("Экспорт .json: \(url.lastPathComponent)")
        }
    }

    func importBackupJSON() {
        guard let imported = ExportManager.importBackup() else { return }
        // объединяем прогресс, закладки и планы без потери текущих
        for (hash, prog) in imported.progress {
            if let existing = appState.progress[hash] {
                if prog.updatedAt >= existing.updatedAt {
                    appState.progress[hash] = prog
                }
            } else {
                appState.progress[hash] = prog
            }
        }
        for plan in imported.plannedAnimes {
            if !appState.plannedAnimes.contains(where: { $0.id == plan.id }) {
                appState.plannedAnimes.append(plan)
            }
        }
        for bm in imported.bookmarks {
            if !appState.bookmarks.contains(where: { $0.torrentHash == bm.torrentHash && $0.episodeNumber == bm.episodeNumber }) {
                appState.bookmarks.append(bm)
            }
        }
        for (k, v) in imported.fileDurations {
            appState.fileDurations[k] = v
        }
        for item in imported.cachedTorrents {
            if !torrents.contains(where: { $0.hash == item.hash }) {
                torrents.append(item)
                if isServerReady {
                    Task {
                        _ = try? await client.addTorrent(link: "magnet:?xt=urn:btih:\(item.hash)", title: item.displayTitle)
                    }
                }
            }
        }
        appState.cachedTorrents = torrents
        rebuildTabCounts()
        store.save(appState)
        AppLogger.shared.info("Резервная копия импортирована")
    }

    func formatMinute(_ seconds: Int) -> String {
        let mins = seconds / 60
        let secs = seconds % 60
        return String(format: "%d:%02d", mins, secs)
    }
}
