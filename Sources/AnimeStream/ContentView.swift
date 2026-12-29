import SwiftUI
import UniformTypeIdentifiers

// главное окно приложения
struct ContentView: View {
    @ObservedObject var vm: AppViewModel
    @State private var episodeFilter: String = ""
    @State private var customMinuteText: String = ""
    @State private var isDropTargeted: Bool = false

    // раскрытые папки серий в сайдбаре (для вкладок просмотрено / планы)
    @State private var expandedFolderHashes: Set<String> = []

    // выбранная кликом серия (не запускает плеер до нажатия кнопки Смотреть)
    @State private var pickedFileId: Int? = nil
    @State private var pickedEpisode: Int? = nil

    // окно ручного ввода минуты:секунды при добавлении закладки через ПКМ
    @State private var bookmarkTarget: (torrent: TorrentItem, file: TorrentFileStat, episode: Int)? = nil
    @State private var bookmarkTimeText: String = ""

    // режим массового выделения файлов и серий
    @State private var isSelectionMode: Bool = false
    @State private var selectedFileIds: Set<Int> = []
    @State private var selectedEpisodes: Set<Int> = []
    @State private var bulkMoveTorrentToo: Bool = false

    private let episodeChipColumns = [
        GridItem(.adaptive(minimum: 78, maximum: 96), spacing: 6)
    ]

    var body: some View {
        NavigationSplitView {
            sidebar
        } detail: {
            switch vm.detailSection {
            case .settings:
                SettingsInlineView(vm: vm)
            case .search:
                SearchInlineView(vm: vm)
            case .torrent:
                detailArea
            }
        }
        .frame(minWidth: 940, minHeight: 600)
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            handleDrop(providers: providers)
        }
        .overlay {
            if isDropTargeted {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: [6]))
                    .background(Color.accentColor.opacity(0.08))
                    .padding(8)
                    .allowsHitTesting(false)
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    Task { await vm.refreshTorrents(forceFetchSelected: true) }
                } label: {
                    Label("Обновить", systemImage: "arrow.clockwise")
                }
                .disabled(!vm.isServerReady)

                Button {
                    vm.detailSection = (vm.detailSection == .settings) ? .torrent : .settings
                } label: {
                    Label("Настройки", systemImage: vm.detailSection == .settings ? "slider.horizontal.3" : "gearshape")
                }
                .help("Открыть настройки внутри окна")
            }
        }
        .sheet(isPresented: Binding(
            get: { bookmarkTarget != nil },
            set: { if !$0 { bookmarkTarget = nil } }
        )) {
            if let target = bookmarkTarget {
                bookmarkTimeSheet(torrent: target.torrent, file: target.file, episode: target.episode)
            }
        }
    }

    // боковая панель с равными кнопками, постерами, папками и закладками
    private var sidebar: some View {
        let items = vm.filteredTorrents(for: vm.activeTab)
        let showPlans = (vm.activeTab == .planned || vm.activeTab == .all)
        let showBookmarks = (vm.activeTab == .bookmarks)
        let q = vm.librarySearch.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let plans = showPlans ? vm.appState.plannedAnimes.filter { q.isEmpty || $0.title.lowercased().contains(q) } : []
        let bookmarks = showBookmarks ? vm.appState.bookmarks.filter { q.isEmpty || $0.torrentTitle.lowercased().contains(q) || String($0.episodeNumber).contains(q) } : []
        let tabs = vm.visibleTabs

        return VStack(spacing: 0) {
            VStack(spacing: 8) {
                // кнопка поиска и добавления в спокойном нативном стиле
                Button {
                    vm.detailSection = .search
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "plus.magnifyingglass")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Text("Поиск и добавление")
                            .font(.subheadline)
                            .fontWeight(.medium)
                            .foregroundStyle(.primary)
                        Spacer()
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity)
                    .background(vm.detailSection == .search ? Color.primary.opacity(0.10) : Color(nsColor: .controlBackgroundColor).opacity(0.65))
                    .cornerRadius(8)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(vm.detailSection == .search ? Color.secondary.opacity(0.45) : Color.secondary.opacity(0.16), lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)

                // вкладки статусов и закладки (все равные по стилю)
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                    ForEach(tabs) { tab in
                        tabButton(tab)
                    }
                }

                // поиск по своей библиотеке
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextField("Поиск в библиотеке...", text: $vm.librarySearch)
                        .textFieldStyle(.plain)
                        .font(.subheadline)
                    if !vm.librarySearch.isEmpty {
                        Button {
                            vm.librarySearch = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(Color(nsColor: .controlBackgroundColor))
                .cornerRadius(8)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.secondary.opacity(0.18)))
            }
            .padding(10)

            Divider()

            if showBookmarks {
                if bookmarks.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "bookmark")
                            .font(.system(size: 26))
                            .foregroundStyle(.secondary)
                        Text("Закладок пока нет")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Text("Нажми ПКМ по любой серии и выбери «В закладки»")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .padding()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 8) {
                            ForEach(bookmarks) { bm in
                                bookmarkRow(bm)
                            }
                        }
                        .padding(10)
                    }
                }
            } else if items.isEmpty && plans.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "film.stack")
                        .font(.system(size: 28))
                        .foregroundStyle(.secondary)
                    Text("В разделе «\(vm.activeTab.title)» пусто")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Button("Найти или добавить") {
                        vm.detailSection = .search
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                .padding()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(items) { item in
                            sidebarCard(item)
                                .contextMenu {
                                    Menu("Перенести тайтл в...") {
                                        ForEach(WatchStatus.allCases) { st in
                                            Button {
                                                vm.setStatus(st, for: item.hash)
                                            } label: {
                                                Label(st.title, systemImage: st.systemImage)
                                            }
                                        }
                                    }
                                    Button("Обновить список серий") {
                                        Task { await vm.fetchMetadataOnce(hash: item.hash) }
                                    }
                                    Button("Очистить RAM-кэш") {
                                        Task { await vm.dropCache(item.hash) }
                                    }
                                    Divider()
                                    Button("Удалить из библиотеки", role: .destructive) {
                                        Task { await vm.removeTorrent(item.hash) }
                                    }
                                }
                        }

                        if !plans.isEmpty {
                            HStack {
                                Text("Запланированные аниме")
                                    .font(.caption)
                                    .fontWeight(.semibold)
                                    .foregroundStyle(.secondary)
                                Spacer()
                            }
                            .padding(.top, 6)
                            .padding(.horizontal, 4)

                            ForEach(plans) { plan in
                                plannedRow(plan)
                            }
                        }
                    }
                    .padding(10)
                }
            }

            Divider()
            HStack(spacing: 6) {
                Circle()
                    .fill(vm.isServerReady ? Color.green : Color.orange)
                    .frame(width: 7, height: 7)
                Text(vm.serverStatus)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer()
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
        }
        .navigationSplitViewColumnWidth(min: 285, ideal: 305, max: 360)
    }

    private func tabButton(_ tab: LibraryTab) -> some View {
        let active = (vm.activeTab == tab)
        let count = vm.countForTab(tab)
        return Button {
            vm.activeTab = tab
        } label: {
            HStack(spacing: 4) {
                Text(tab.title)
                    .font(.system(size: 12, weight: active ? .semibold : .medium))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                Spacer(minLength: 2)
                Text("\(count)")
                    .font(.system(size: 11, weight: .semibold))
                    .monospacedDigit()
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(active ? Color.accentColor.opacity(0.22) : Color.secondary.opacity(0.14))
                    .foregroundStyle(active ? Color.accentColor : .secondary)
                    .cornerRadius(5)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity)
            .background(active ? Color.accentColor.opacity(0.14) : Color(nsColor: .controlBackgroundColor).opacity(0.6))
            .cornerRadius(8)
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(active ? Color.accentColor.opacity(0.45) : Color.secondary.opacity(0.14), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    // карточка в сайдбаре с постером и раскрывающейся папкой серий для текущей вкладки
    private func sidebarCard(_ item: TorrentItem) -> some View {
        let isSelected = (vm.detailSection == .torrent && vm.selectedTorrentHash == item.hash)
        let total = item.videoFiles.count
        let watched = vm.appState.progress[item.hash]?.watchedFileIds.count ?? 0
        let lastEp = vm.lastEpisodeNumber(torrentHash: item.hash)
        let lastSec = vm.appState.progress[item.hash]?.lastPositionSeconds
        let st = vm.status(for: item.hash)
        let ratio: Double = total > 0 ? Double(watched) / Double(total) : 0

        // серии в папке для активной вкладки (например просмотренные или в планах)
        let folderStatus: WatchStatus? = {
            switch vm.activeTab {
            case .watching: return .watching
            case .completed: return .completed
            case .planned: return .planned
            case .bookmarks, .all: return nil
            }
        }()
        let folderEpisodes = folderStatus.map { vm.episodesWithStatus($0, for: item.hash) } ?? []
        let isExpanded = expandedFolderHashes.contains(item.hash)

        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 9) {
                // постер аниме из shikimori (с локальным кэшем)
                CachedPosterView(url: vm.posterURL(for: item.hash))
                    .frame(width: 40, height: 56)
                    .clipped()
                    .cornerRadius(6)

                VStack(alignment: .leading, spacing: 5) {
                    Text(item.displayTitle)
                        .font(.subheadline)
                        .fontWeight(.medium)
                        .lineLimit(2)
                        .foregroundStyle(.primary)

                    HStack(spacing: 5) {
                        Image(systemName: st.systemImage)
                            .font(.caption2)
                            .foregroundStyle(statusColor(st))
                        if let ep = lastEp {
                            let posPart = (lastSec ?? 0) > 10 ? " (\(vm.formatMinute(lastSec!)))" : ""
                            Text("Сер. \(ep)\(posPart)")
                                .font(.caption2)
                                .foregroundStyle(Color.accentColor)
                        } else if total > 0 {
                            Text("\(watched) из \(total) ф.")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                    }

                    if total > 0 {
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.secondary.opacity(0.18))
                                Capsule()
                                    .fill(statusColor(st))
                                    .frame(width: max(0, geo.size.width * ratio))
                            }
                        }
                        .frame(height: 3)
                    }
                }
            }
            .contentShape(Rectangle())
            .onTapGesture {
                resetSelection()
                vm.selectTorrent(item.hash)
            }

            // папка серий в текущей вкладке (как в watchmark)
            if !folderEpisodes.isEmpty, let fst = folderStatus {
                VStack(alignment: .leading, spacing: 6) {
                    Button {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            if isExpanded {
                                expandedFolderHashes.remove(item.hash)
                            } else {
                                expandedFolderHashes.insert(item.hash)
                            }
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: isExpanded ? "folder.fill" : "folder")
                                .font(.caption2)
                                .foregroundStyle(statusColor(fst))
                            Text("Серии в «\(fst.title)»: \(folderEpisodes.count)")
                                .font(.caption2)
                                .fontWeight(.medium)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                                .font(.system(size: 9))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 7)
                        .padding(.vertical, 4)
                        .background(statusColor(fst).opacity(0.10))
                        .cornerRadius(6)
                    }
                    .buttonStyle(.plain)

                    if isExpanded {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 52, maximum: 66), spacing: 4)], spacing: 4) {
                            ForEach(folderEpisodes, id: \.self) { ep in
                                Button {
                                    resetSelection()
                                    vm.selectTorrent(item.hash)
                                    episodeFilter = String(ep)
                                } label: {
                                    Text("Сер. \(ep)")
                                        .font(.system(size: 10, weight: .medium))
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 3)
                                        .background(Color(nsColor: .windowBackgroundColor).opacity(0.85))
                                        .cornerRadius(5)
                                        .overlay(RoundedRectangle(cornerRadius: 5).stroke(statusColor(fst).opacity(0.35), lineWidth: 1))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
        }
        .padding(9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(isSelected ? Color.accentColor.opacity(0.15) : Color(nsColor: .controlBackgroundColor).opacity(0.55))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(isSelected ? Color.accentColor.opacity(0.5) : Color.secondary.opacity(0.12), lineWidth: 1)
        )
    }

    private var posterPlaceholder: some View {
        ZStack {
            Color.secondary.opacity(0.14)
            Image(systemName: "film")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func plannedRow(_ plan: PlannedAnime) -> some View {
        HStack(spacing: 8) {
            if let urlStr = plan.posterURL, let url = URL(string: urlStr) {
                CachedPosterView(url: url)
                    .frame(width: 36, height: 50)
                    .clipped()
                    .cornerRadius(5)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(plan.title)
                    .font(.caption)
                    .fontWeight(.medium)
                    .lineLimit(2)
                HStack(spacing: 6) {
                    if let y = plan.year, !y.isEmpty { Text(y) }
                    if let s = plan.score, s != "0.0", !s.isEmpty { Text(s) }
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                vm.searchQuery = plan.title
                vm.detailSection = .search
                Task { await vm.runSearch() }
            } label: {
                Image(systemName: "magnifyingglass")
                    .font(.caption)
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)
            .help("Найти раздачи")
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .controlBackgroundColor).opacity(0.5)))
        .contextMenu {
            Button("Найти раздачи") {
                vm.searchQuery = plan.title
                vm.detailSection = .search
                Task { await vm.runSearch() }
            }
            Button("Убрать из планов", role: .destructive) {
                vm.removePlan(id: plan.id)
            }
        }
    }

    private func bookmarkRow(_ bm: BookmarkItem) -> some View {
        HStack(spacing: 9) {
            CachedPosterView(url: vm.posterURL(for: bm.torrentHash))
                .frame(width: 36, height: 50)
                .clipped()
                .cornerRadius(5)

            VStack(alignment: .leading, spacing: 3) {
                Text(bm.torrentTitle)
                    .font(.caption)
                    .fontWeight(.medium)
                    .lineLimit(2)
                HStack(spacing: 6) {
                    Text("Сер. \(bm.episodeNumber)")
                        .fontWeight(.semibold)
                    if bm.positionSeconds > 0 {
                        Text(vm.formatMinute(bm.positionSeconds))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
                .font(.caption2)
                .foregroundStyle(.primary)
            }
            Spacer()
            Button {
                vm.removeBookmark(id: bm.id)
            } label: {
                Image(systemName: "xmark")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("Удалить закладку")
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .controlBackgroundColor).opacity(0.55)))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.secondary.opacity(0.14), lineWidth: 1))
        .contentShape(Rectangle())
        .onTapGesture {
            resetSelection()
            vm.selectTorrent(bm.torrentHash)
            episodeFilter = String(bm.episodeNumber)
            pickedFileId = bm.fileId
            pickedEpisode = bm.episodeNumber
            if bm.positionSeconds > 0 {
                customMinuteText = vm.formatMinute(bm.positionSeconds)
            }
        }
        .contextMenu {
            Button("Открыть серию") {
                resetSelection()
                vm.selectTorrent(bm.torrentHash)
                episodeFilter = String(bm.episodeNumber)
                pickedFileId = bm.fileId
                pickedEpisode = bm.episodeNumber
                if bm.positionSeconds > 0 {
                    customMinuteText = vm.formatMinute(bm.positionSeconds)
                }
            }
            if let torrent = vm.torrents.first(where: { $0.hash == bm.torrentHash }),
               let file = torrent.videoFiles.first(where: { $0.id == bm.fileId }) {
                Button("Смотреть в IINA (\(vm.formatMinute(bm.positionSeconds)))") {
                    vm.playEpisode(
                        torrentHash: torrent.hash,
                        file: file,
                        torrentTitle: torrent.displayTitle,
                        episodeNumber: bm.episodeNumber,
                        startSeconds: bm.positionSeconds
                    )
                }
            }
            Divider()
            Button("Удалить закладку", role: .destructive) {
                vm.removeBookmark(id: bm.id)
            }
        }
    }

    // правая панель с деталями, массовым выделением и списком серий
    private var detailArea: some View {
        VStack(spacing: 0) {
            if let error = vm.errorMessage {
                statusBanner(text: error, isError: true) { vm.errorMessage = nil }
            }

            if let torrent = vm.selectedTorrent {
                torrentHeader(torrent)
                if isSelectionMode {
                    bulkActionBar(torrent)
                }
                Divider()
                episodesList(torrent)
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "play.rectangle.on.rectangle")
                        .font(.system(size: 38))
                        .foregroundStyle(.secondary)
                    Text("Выбери аниме слева или открой «Поиск и добавление»")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private func statusBanner(text: String, isError: Bool, onDismiss: @escaping () -> Void) -> some View {
        HStack(spacing: 8) {
            Image(systemName: isError ? "exclamationmark.triangle.fill" : "info.circle.fill")
                .foregroundStyle(isError ? .red : .accentColor)
            Text(text)
                .font(.caption)
                .lineLimit(2)
            Spacer()
            Button {
                onDismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.caption2)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(isError ? Color.red.opacity(0.12) : Color.accentColor.opacity(0.10))
    }

    private func torrentHeader(_ torrent: TorrentItem) -> some View {
        let files = torrent.videoFiles
        let nextFile = resolveContinueFile(torrent: torrent, files: files)
        let badges = extractQualityBadges(from: torrent.displayTitle)
        let currentStatus = vm.status(for: torrent.hash)
        let lastEp = vm.lastEpisodeNumber(torrentHash: torrent.hash)

        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                // постер аниме в шапке
                if let pUrl = vm.posterURL(for: torrent.hash) {
                    CachedPosterView(url: pUrl)
                        .frame(width: 48, height: 68)
                        .clipped()
                        .cornerRadius(7)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text(torrent.displayTitle)
                        .font(.title3)
                        .fontWeight(.semibold)
                        .lineLimit(2)

                    HStack(spacing: 8) {
                        Menu {
                            ForEach(WatchStatus.allCases) { st in
                                Button {
                                    vm.setStatus(st, for: torrent.hash)
                                } label: {
                                    Label(st.title, systemImage: st.systemImage)
                                }
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: currentStatus.systemImage)
                                Text(currentStatus.title)
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 8))
                            }
                            .font(.system(size: 11, weight: .semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(statusColor(currentStatus).opacity(0.16))
                            .foregroundStyle(statusColor(currentStatus))
                            .cornerRadius(6)
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()

                        ForEach(badges, id: \.self) { badge in
                            Text(badge)
                                .font(.system(size: 10, weight: .bold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.secondary.opacity(0.15))
                                .foregroundStyle(.primary)
                                .cornerRadius(5)
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }

                Spacer()

                if let file = nextFile {
                    let isLoading = (vm.loadingFileId == file.id)
                    Button {
                        let startSec = customStartSeconds()
                        vm.playEpisode(
                            torrentHash: torrent.hash,
                            file: file,
                            torrentTitle: torrent.displayTitle,
                            episodeNumber: lastEp,
                            startSeconds: startSec
                        )
                    } label: {
                        HStack(spacing: 6) {
                            if isLoading {
                                ProgressView().controlSize(.small)
                            } else {
                                Image(systemName: "play.fill")
                            }
                            let label = lastEp.map { "Продолжить: сер. \($0)" }
                                ?? (file.episodeLabel.map { "Смотреть: \($0)" } ?? "Открыть в IINA")
                            Text(label)
                                .fontWeight(.medium)
                        }
                        .padding(.horizontal, 4)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(isLoading)
                }
            }

            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                        .font(.caption)
                    TextField("Введи номер серии (напр. 74)...", text: $episodeFilter)
                        .textFieldStyle(.plain)
                        .font(.subheadline)
                    if !episodeFilter.isEmpty {
                        Button {
                            episodeFilter = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .background(Color(nsColor: .controlBackgroundColor))
                .cornerRadius(8)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.secondary.opacity(0.22)))

                HStack(spacing: 5) {
                    Image(systemName: "clock")
                        .foregroundStyle(.secondary)
                        .font(.caption)
                    TextField("Мин.", text: $customMinuteText)
                        .textFieldStyle(.plain)
                        .font(.subheadline)
                        .frame(width: 48)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(Color(nsColor: .controlBackgroundColor))
                .cornerRadius(8)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.secondary.opacity(0.22)))
                .help("Запустить с конкретной минуты (например 52 или 52:30)")

                Button {
                    if isSelectionMode {
                        resetSelection()
                    } else {
                        isSelectionMode = true
                    }
                } label: {
                    Label(isSelectionMode ? "Готово" : "Выбрать", systemImage: isSelectionMode ? "checkmark" : "checklist")
                }
                .buttonStyle(.bordered)
                .tint(isSelectionMode ? .accentColor : nil)
                .help("Выделить серии стаком и перенести в нужную вкладку")
            }
        }
        .padding(14)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    // окно ручного ввода минуты и секунды для закладки
    private func bookmarkTimeSheet(torrent: TorrentItem, file: TorrentFileStat, episode: Int) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Закладка: Серия \(episode)")
                .font(.headline)

            Text(torrent.displayTitle)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)

            VStack(alignment: .leading, spacing: 4) {
                Text("Минута и секунда (например 52:30 или 45)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextField("52:30", text: $bookmarkTimeText)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit {
                        let secs = parseTimeString(bookmarkTimeText) ?? 0
                        vm.addBookmark(torrent: torrent, file: file, episodeNumber: episode, seconds: secs)
                        bookmarkTarget = nil
                    }
            }

            HStack {
                Spacer()
                Button("Отмена") {
                    bookmarkTarget = nil
                }
                Button("Сохранить") {
                    let secs = parseTimeString(bookmarkTimeText) ?? 0
                    vm.addBookmark(torrent: torrent, file: file, episodeNumber: episode, seconds: secs)
                    bookmarkTarget = nil
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(16)
        .frame(width: 300)
    }

    private func bulkActionBar(_ torrent: TorrentItem) -> some View {
        let totalSelected = selectedFileIds.count + selectedEpisodes.count
        return HStack(spacing: 10) {
            Button {
                let allIds = Set(torrent.videoFiles.map { $0.id })
                if selectedFileIds.count == allIds.count {
                    selectedFileIds.removeAll()
                    selectedEpisodes.removeAll()
                } else {
                    selectedFileIds = allIds
                }
            } label: {
                Text(selectedFileIds.count == torrent.videoFiles.count ? "Снять все" : "Выбрать все")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            Text("Выбрано: \(totalSelected)")
                .font(.caption)
                .foregroundStyle(.secondary)

            Toggle("И перенести тайтл", isOn: $bulkMoveTorrentToo)
                .toggleStyle(.checkbox)
                .font(.caption)

            Spacer()

            ForEach(WatchStatus.allCases) { st in
                Button {
                    vm.applyBulkStatus(
                        torrent: torrent,
                        selectedFileIds: selectedFileIds,
                        selectedEpisodes: selectedEpisodes,
                        status: st,
                        alsoMoveTorrent: bulkMoveTorrentToo
                    )
                    resetSelection()
                } label: {
                    Label(st.title, systemImage: st.systemImage)
                }
                .buttonStyle(.bordered)
                .tint(statusColor(st))
                .controlSize(.small)
                .disabled(totalSelected == 0)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Color.accentColor.opacity(0.08))
    }

    private func episodesList(_ torrent: TorrentItem) -> some View {
        let allFiles = torrent.videoFiles
        let filtered = allFiles.filter { $0.matchesFilter(episodeFilter) }
        let lastId = vm.lastFileId(torrentHash: torrent.hash)

        return Group {
            if allFiles.isEmpty {
                VStack(spacing: 10) {
                    if vm.isPollingMetadata {
                        ProgressView()
                            .controlSize(.regular)
                        Text("Получаю список серий из торрента...")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    } else if vm.metadataTimedOutHash == torrent.hash {
                        Image(systemName: "wifi.exclamationmark")
                            .font(.title2)
                            .foregroundStyle(.secondary)
                        Text("Не удалось получить список серий")
                            .font(.subheadline)
                            .fontWeight(.medium)
                        Text("Если включен VPN, он может блокировать торрент-пиры - выключи его на пару секунд и нажми «Повторить».")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 360)
                    } else {
                        ProgressView()
                            .controlSize(.regular)
                        Text(torrent.statString ?? "Получаю список серий из торрента...")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    Button("Повторить загрузку списка") {
                        vm.startMetadataPolling(hash: torrent.hash)
                    }
                    .controlSize(.small)
                }
                .padding()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if filtered.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                    Text("Серия «\(episodeFilter)» не найдена в этой раздаче")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Button("Сбросить фильтр") {
                        episodeFilter = ""
                    }
                    .controlSize(.small)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 10) {
                        ForEach(filtered) { file in
                            episodeCard(
                                torrent: torrent,
                                file: file,
                                isLast: lastId == file.id
                            )
                        }
                    }
                    .padding(14)
                }
            }
        }
    }

    private func episodeCard(torrent: TorrentItem, file: TorrentFileStat, isLast: Bool) -> some View {
        let isLoading = (vm.loadingFileId == file.id)
        let titleText = file.episodeLabel ?? file.fileName
        let fStatus = vm.fileStatus(torrentHash: torrent.hash, fileId: file.id)
        let isFileSelected = selectedFileIds.contains(file.id)
        let cachedDur = vm.cachedDuration(hash: torrent.hash, fileId: file.id)
        let probeKey = vm.durationKey(hash: torrent.hash, fileId: file.id)
        let isProbing = (vm.probingFileKey == probeKey)
        let lastEp = vm.lastEpisodeNumber(torrentHash: torrent.hash)

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                if isSelectionMode {
                    Button {
                        if isFileSelected { selectedFileIds.remove(file.id) } else { selectedFileIds.insert(file.id) }
                    } label: {
                        Image(systemName: isFileSelected ? "checkmark.square.fill" : "square")
                            .font(.system(size: 18))
                            .foregroundStyle(isFileSelected ? Color.accentColor : .secondary)
                    }
                    .buttonStyle(.plain)
                    .help("Выбрать файл")
                }

                Text(file.shortBadge)
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .frame(minWidth: 58)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 7)
                    .background(
                        isLast ? Color.accentColor.opacity(0.22) :
                        (fStatus.map { statusColor($0).opacity(0.14) } ?? Color.secondary.opacity(0.12))
                    )
                    .foregroundStyle(isLast ? Color.accentColor : (fStatus.map { statusColor($0) } ?? .primary))
                    .cornerRadius(8)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Text(titleText)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(fStatus == .completed ? .secondary : .primary)

                        if isLast {
                            Text("Текущая")
                                .font(.system(size: 10, weight: .semibold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.accentColor.opacity(0.18))
                                .foregroundStyle(Color.accentColor)
                                .cornerRadius(5)
                        }
                    }

                    HStack(spacing: 8) {
                        Text(file.fileName)
                            .lineLimit(1)
                        if !file.fileExtensionUpper.isEmpty {
                            Text(file.fileExtensionUpper)
                                .fontWeight(.medium)
                        }
                        Text(file.formattedSize)
                            .monospacedDigit()
                        if let dur = cachedDur {
                            Text("\(Int(dur / 60)) мин")
                                .monospacedDigit()
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }

                Spacer()

                if file.isMultiEpisodePack && cachedDur == nil {
                    Button {
                        Task { await vm.probeFileDuration(hash: torrent.hash, fileId: file.id) }
                    } label: {
                        if isProbing {
                            ProgressView().controlSize(.small)
                        } else {
                            Label("Таймкоды", systemImage: "clock.arrow.circlepath")
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(isProbing || !vm.isServerReady)
                }

                Menu {
                    fileContextItems(torrent: torrent, file: file)
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.system(size: 16))
                        .foregroundStyle(.secondary)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("Действия и статусы")

                let activePickedEp: Int? = (pickedFileId == file.id) ? pickedEpisode : nil

                Button {
                    let customSec = customStartSeconds()
                    let targetEp = activePickedEp ?? (file.isMultiEpisodePack ? nil : file.episodeRange?.0)
                    let autoStart: Int? = {
                        if let customSec { return customSec }
                        if let ep = targetEp {
                            return vm.savedPosition(torrentHash: torrent.hash, fileId: file.id, episode: ep)
                                ?? file.estimatedStartSeconds(forEpisode: ep, totalDuration: cachedDur)
                        }
                        return nil
                    }()
                    vm.playEpisode(
                        torrentHash: torrent.hash,
                        file: file,
                        torrentTitle: torrent.displayTitle,
                        episodeNumber: targetEp,
                        startSeconds: autoStart
                    )
                } label: {
                    HStack(spacing: 5) {
                        if isLoading {
                            ProgressView().controlSize(.small)
                            Text("Буфер...")
                        } else {
                            Image(systemName: "play.fill")
                            if let ep = activePickedEp {
                                Text("Смотреть \(ep)")
                            } else if customStartSeconds() != nil {
                                Text("С \(customMinuteText) м.")
                            } else {
                                Text("Смотреть")
                            }
                        }
                    }
                    .frame(minWidth: 94)
                }
                .buttonStyle(.borderedProminent)
                .tint(isLast ? .accentColor : .blue.opacity(0.85))
                .controlSize(.regular)
                .disabled(isLoading)
            }

            if file.isMultiEpisodePack {
                let eps = file.individualEpisodes
                let highlightEp = Int(episodeFilter.trimmingCharacters(in: .whitespacesAndNewlines))
                LazyVGrid(columns: episodeChipColumns, spacing: 6) {
                    ForEach(eps, id: \.self) { ep in
                        let startSec = file.estimatedStartSeconds(forEpisode: ep, totalDuration: cachedDur)
                        let savedSec = vm.savedPosition(torrentHash: torrent.hash, fileId: file.id, episode: ep)
                        let epSt = vm.episodeStatus(torrentHash: torrent.hash, episode: ep)
                        let isPicked = (pickedFileId == file.id && pickedEpisode == ep)
                        let isCurrentWatching = (epSt == .watching || lastEp == ep)
                        let isFilterMatch = (highlightEp == ep)
                        let isEpSelected = selectedEpisodes.contains(ep)
                        let isLoadingEp = (isLoading && vm.loadingEpisodeNumber == ep)

                        Button {
                            if isSelectionMode {
                                if isEpSelected { selectedEpisodes.remove(ep) } else { selectedEpisodes.insert(ep) }
                            } else {
                                // клик просто выбирает серию, плеер открывается по кнопке Смотреть
                                if isPicked {
                                    pickedFileId = nil
                                    pickedEpisode = nil
                                } else {
                                    pickedFileId = file.id
                                    pickedEpisode = ep
                                }
                            }
                        } label: {
                            VStack(spacing: 1) {
                                HStack(spacing: 3) {
                                    if isLoadingEp {
                                        ProgressView().controlSize(.mini)
                                    } else if isSelectionMode {
                                        Image(systemName: isEpSelected ? "checkmark.square.fill" : "square")
                                            .font(.system(size: 10))
                                            .foregroundStyle(isEpSelected ? Color.accentColor : .secondary)
                                    } else if let st = epSt {
                                        Image(systemName: st == .completed ? "checkmark" : (st == .planned ? "bookmark.fill" : "play.fill"))
                                            .font(.system(size: 8, weight: .bold))
                                            .foregroundStyle(statusColor(st))
                                    }
                                    Text("Сер. \(ep)")
                                        .font(.system(size: 11, weight: (isPicked || isCurrentWatching) ? .bold : .semibold))
                                }
                                let displaySec = savedSec ?? startSec
                                Text(displaySec == 0 ? "0:00" : (savedSec != nil ? vm.formatMinute(displaySec) : "~\(vm.formatMinute(displaySec))"))
                                    .font(.system(size: 10))
                                    .monospacedDigit()
                                    .foregroundStyle(savedSec != nil ? Color.accentColor : .secondary)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 5)
                            .background(
                                isEpSelected ? Color.accentColor.opacity(0.28) :
                                isCurrentWatching ? Color.accentColor.opacity(0.16) :
                                isPicked ? Color.primary.opacity(0.09) :
                                (epSt.map { statusColor($0).opacity(0.10) } ?? Color(nsColor: .windowBackgroundColor).opacity(0.8))
                            )
                            .cornerRadius(7)
                            .overlay(
                                RoundedRectangle(cornerRadius: 7)
                                    .stroke(
                                        isEpSelected ? Color.accentColor :
                                        isPicked ? Color.primary.opacity(0.65) :
                                        (isCurrentWatching || isFilterMatch) ? Color.accentColor.opacity(0.75) :
                                        Color.secondary.opacity(0.18),
                                        lineWidth: (isEpSelected || isPicked || isCurrentWatching || isFilterMatch) ? 1.5 : 1
                                    )
                            )
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button {
                                vm.playEpisode(
                                    torrentHash: torrent.hash,
                                    file: file,
                                    torrentTitle: torrent.displayTitle,
                                    episodeNumber: ep,
                                    startSeconds: savedSec ?? startSec
                                )
                            } label: {
                                Label("Смотреть (~\(vm.formatMinute(savedSec ?? startSec)))", systemImage: "play.fill")
                            }
                            Divider()
                            Button {
                                vm.addBookmark(torrent: torrent, file: file, episodeNumber: ep, seconds: savedSec ?? startSec)
                            } label: {
                                Label("В закладки (\(vm.formatMinute(savedSec ?? startSec)))", systemImage: "bookmark")
                            }
                            Button {
                                bookmarkTimeText = vm.formatMinute(savedSec ?? startSec)
                                bookmarkTarget = (torrent: torrent, file: file, episode: ep)
                            } label: {
                                Label("В закладки с минутой и секундой...", systemImage: "clock.badge.plus")
                            }
                            Divider()
                            ForEach(WatchStatus.allCases) { st in
                                Button {
                                    vm.setEpisodeStatus(st, torrentHash: torrent.hash, fileId: file.id, episode: ep)
                                } label: {
                                    Label("Серия \(ep) -> \(st.title)", systemImage: st.systemImage)
                                }
                            }
                            if epSt != nil || savedSec != nil || lastEp == ep {
                                Button {
                                    vm.clearEpisodeStatus(torrentHash: torrent.hash, episode: ep)
                                } label: {
                                    Label("Сбросить статус серии", systemImage: "xmark.circle")
                                }
                            }
                            Divider()
                            Button {
                                vm.markEpisodesUpTo(torrent: torrent, targetEpisode: ep)
                            } label: {
                                Label("Отметить серии 1-\(ep) как Просмотрено", systemImage: "checkmark.circle.badge.plus")
                            }
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(isFileSelected ? Color.accentColor.opacity(0.14) : (isLast ? Color.accentColor.opacity(0.06) : Color(nsColor: .controlBackgroundColor).opacity(0.7)))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke((isFileSelected || isLast) ? Color.accentColor.opacity(0.45) : Color.secondary.opacity(0.14), lineWidth: 1)
        )
        .contextMenu {
            fileContextItems(torrent: torrent, file: file)
        }
    }

    @ViewBuilder
    private func fileContextItems(torrent: TorrentItem, file: TorrentFileStat) -> some View {
        ForEach(WatchStatus.allCases) { st in
            Button {
                vm.setFileStatus(st, torrentHash: torrent.hash, fileId: file.id)
            } label: {
                Label("В «\(st.title)»", systemImage: st.systemImage)
            }
        }
        Button {
            vm.clearFileStatus(torrent: torrent, file: file)
        } label: {
            Label("Сбросить статус", systemImage: "xmark.circle")
        }
        if let (startEp, _) = file.episodeRange, !file.isMultiEpisodePack {
            Divider()
            Button {
                let sec = vm.savedPosition(torrentHash: torrent.hash, fileId: file.id, episode: startEp) ?? 0
                bookmarkTimeText = vm.formatMinute(sec)
                bookmarkTarget = (torrent: torrent, file: file, episode: startEp)
            } label: {
                Label("В закладки с минутой...", systemImage: "bookmark")
            }
        }
        if let (_, endEp) = file.episodeRange {
            Divider()
            Button {
                vm.markEpisodesUpTo(torrent: torrent, targetEpisode: endEp)
            } label: {
                Label("Отметить все до \(endEp) серии как Просмотрено", systemImage: "checkmark.circle.badge.plus")
            }
        }
        Divider()
        Button {
            isSelectionMode = true
            selectedFileIds.insert(file.id)
        } label: {
            Label("Выбрать для группового действия", systemImage: "checklist")
        }
    }

    private func statusColor(_ st: WatchStatus) -> Color {
        switch st {
        case .watching: return .accentColor
        case .completed: return .green
        case .planned: return .orange
        }
    }

    private func resetSelection() {
        isSelectionMode = false
        selectedFileIds.removeAll()
        selectedEpisodes.removeAll()
        bulkMoveTorrentToo = false
    }

    private func parseTimeString(_ raw: String) -> Int? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.contains(":") {
            let parts = trimmed.split(separator: ":").compactMap { Int($0) }
            if parts.count == 2 { return parts[0] * 60 + parts[1] }
            if parts.count == 3 { return parts[0] * 3600 + parts[1] * 60 + parts[2] }
        }
        if let mins = Int(trimmed), mins >= 0 {
            return mins * 60
        }
        return nil
    }

    private func customStartSeconds() -> Int? {
        let secs = parseTimeString(customMinuteText)
        return (secs ?? 0) > 0 ? secs : nil
    }

    private func extractQualityBadges(from title: String) -> [String] {
        let upper = title.uppercased()
        var out: [String] = []
        if upper.contains("4K") || upper.contains("2160P") { out.append("4K") }
        else if upper.contains("1080P") { out.append("1080p") }
        if upper.contains("HDR") || upper.contains("DV") { out.append("HDR") }
        if upper.contains("DEEP") || upper.contains("ДИП") { out.append("DEEP") }
        return out
    }

    private func resolveContinueFile(torrent: TorrentItem, files: [TorrentFileStat]) -> TorrentFileStat? {
        guard !files.isEmpty else { return nil }
        if let lastId = vm.lastFileId(torrentHash: torrent.hash),
           let idx = files.firstIndex(where: { $0.id == lastId }) {
            return files[idx]
        }
        return files.first
    }

    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        var handled = false
        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                    guard let data = item as? Data,
                          let url = URL(dataRepresentation: data, relativeTo: nil),
                          url.pathExtension.lowercased() == "torrent" else {
                        return
                    }
                    Task { @MainActor in
                        await vm.uploadTorrentFile(url: url)
                    }
                }
                handled = true
            }
        }
        return handled
    }
}
