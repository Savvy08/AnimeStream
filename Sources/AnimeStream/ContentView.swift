import SwiftUI
import UniformTypeIdentifiers

// главное окно приложения
struct ContentView: View {
    @ObservedObject var vm: AppViewModel
    @ObservedObject private var updater = AppUpdater.shared
    @State private var episodeFilter: String = ""
    @State private var customMinuteText: String = ""
    @State private var isDropTargeted: Bool = false

    // раскрытые папки серий в сайдбаре
    @State private var expandedFolderHashes: Set<String> = []

    // выбранная кликом серия (не запускает плеер до нажатия кнопки Смотреть)
    @State private var pickedFileId: Int? = nil
    @State private var pickedEpisode: Int? = nil

    // режим массового выделения файлов и серий
    @State private var isSelectionMode: Bool = false
    @State private var selectedFileIds: Set<Int> = []
    @State private var selectedEpisodes: Set<Int> = []
    @State private var bulkMoveTorrentToo: Bool = false
    @State private var showProfilePopover: Bool = false
    @State private var sidebarYummyLimit: Int = 40

    private let episodeChipColumns = [
        GridItem(.adaptive(minimum: 78, maximum: 96), spacing: 6)
    ]

    var body: some View {
        NavigationSplitView {
            sidebar
                .background(AppPalette.sidebar)
        } detail: {
            Group {
                switch vm.detailSection {
                case .home:
                    HomeShowcaseView(vm: vm)
                case .settings:
                    SettingsInlineView(vm: vm)
                case .search:
                    SearchInlineView(vm: vm)
                case .torrent:
                    detailArea
                case .online(let animeId, let title, let posterURL):
                    OnlinePlayerInlineView(vm: vm, animeId: animeId, title: title, posterURL: posterURL)
                }
            }
            .background(AppPalette.canvas)
            .ignoresSafeArea(.container, edges: .top)
            .animation(vm.uiAnimation, value: vm.detailSection)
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
    }

    // боковая панель с вкладками статусов, пространствами и сортировкой
    private var sidebar: some View {
        let showTorrents = vm.appState.combineWorkspaces || vm.appState.activeWorkspace == .torrents
        let showYummy = vm.appState.combineWorkspaces || vm.appState.activeWorkspace == .yummyanime
        let items = showTorrents ? vm.filteredTorrents(for: vm.activeTab) : []
        let yummyItems = showYummy ? vm.filteredYummyEntries(for: vm.activeTab) : []
        let tabs = vm.visibleTabs

        return VStack(spacing: 0) {
            VStack(spacing: 8) {
                // верхняя навигация: главная витрина и поиск (равные спокойные кнопки)
                HStack(spacing: 6) {
                    Button {
                        vm.detailSection = .home
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "house")
                                .font(.subheadline)
                                .foregroundStyle(vm.detailSection == .home ? Color.accentColor : .secondary)
                            Text("Главная")
                                .font(.subheadline)
                                .fontWeight(.medium)
                                .foregroundStyle(.primary)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity)
                        .background(vm.detailSection == .home ? Color.accentColor.opacity(0.14) : AppPalette.surface)
                        .cornerRadius(9)
                        .overlay(
                            RoundedRectangle(cornerRadius: 9)
                                .stroke(vm.detailSection == .home ? Color.accentColor.opacity(0.45) : AppPalette.border, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)

                    Button {
                        vm.detailSection = .search
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "plus.magnifyingglass")
                                .font(.subheadline)
                                .foregroundStyle(vm.detailSection == .search ? Color.accentColor : .secondary)
                            Text("Поиск")
                                .font(.subheadline)
                                .fontWeight(.medium)
                                .foregroundStyle(.primary)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity)
                        .background(vm.detailSection == .search ? Color.accentColor.opacity(0.14) : AppPalette.surface)
                        .cornerRadius(9)
                        .overlay(
                            RoundedRectangle(cornerRadius: 9)
                                .stroke(vm.detailSection == .search ? Color.accentColor.opacity(0.45) : AppPalette.border, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }

                // вкладки статусов (четыре равные кнопки, цифры никогда не переносятся)
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                    ForEach(tabs) { tab in
                        tabButton(tab)
                    }
                }

                // поиск по библиотеке и кнопка сортировки
                HStack(spacing: 6) {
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
                    .background(AppPalette.input)
                    .cornerRadius(8)
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(AppPalette.border))

                    Menu {
                        ForEach(LibrarySortOrder.allCases) { order in
                            Button {
                                vm.setSortOrder(order)
                            } label: {
                                HStack {
                                    Text(order.title)
                                    if vm.appState.sortOrder == order {
                                        Image(systemName: "checkmark")
                                    }
                                }
                            }
                        }
                    } label: {
                        Image(systemName: "arrow.up.arrow.down")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(width: 28, height: 28)
                            .background(AppPalette.surface)
                            .cornerRadius(8)
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(AppPalette.border))
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .help("Сортировка: \(vm.appState.sortOrder.title)")
                }
            }
            .padding(10)

            Divider()

            if items.isEmpty && yummyItems.isEmpty {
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
                    .buttonStyle(AppButtonStyle(variant: .secondary, compact: true))
                }
                .padding()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        if !items.isEmpty {
                            if vm.appState.combineWorkspaces && !yummyItems.isEmpty {
                                HStack {
                                    Text("Торренты")
                                        .font(.caption)
                                        .fontWeight(.semibold)
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                }
                                .padding(.horizontal, 4)
                            }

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
                        }

                        if !yummyItems.isEmpty {
                            if vm.appState.combineWorkspaces && !items.isEmpty {
                                HStack {
                                    Text("YummyAnime")
                                        .font(.caption)
                                        .fontWeight(.semibold)
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                }
                                .padding(.top, 6)
                                .padding(.horizontal, 4)
                            }

                            ForEach(yummyItems.prefix(sidebarYummyLimit)) { entry in
                                yummySidebarRow(entry)
                            }

                            if yummyItems.count > sidebarYummyLimit {
                                Button("Показать еще (\(min(40, yummyItems.count - sidebarYummyLimit)) из \(yummyItems.count - sidebarYummyLimit))") {
                                    sidebarYummyLimit += 40
                                }
                                .buttonStyle(AppButtonStyle(variant: .secondary, compact: true))
                                .frame(maxWidth: .infinity)
                                .padding(.top, 4)
                            }
                        }
                    }
                    .padding(10)
                }
            }

            // нижняя панель: профиль, настройки, обновление и пространства (только иконки)
            Divider()
            HStack(spacing: 6) {
                profileIconButton

                Button {
                    vm.detailSection = (vm.detailSection == .settings) ? (vm.selectedTorrent != nil ? .torrent : .home) : .settings
                } label: {
                    ZStack(alignment: .topTrailing) {
                        Image(systemName: vm.detailSection == .settings ? "gearshape.fill" : "gearshape")
                            .font(.system(size: 14))
                            .foregroundStyle(vm.detailSection == .settings ? Color.accentColor : .secondary)
                            .frame(width: 30, height: 30)
                        if updater.available != nil {
                            Circle()
                                .fill(Color.green)
                                .frame(width: 7, height: 7)
                                .offset(x: -4, y: 4)
                        }
                    }
                    .background(vm.detailSection == .settings ? Color.accentColor.opacity(0.14) : Color.clear)
                    .cornerRadius(8)
                }
                .buttonStyle(.plain)
                .help(updater.available.map { "Настройки (доступно обновление v\($0.version))" } ?? "Настройки")

                Button {
                    Task { await vm.refreshTorrents(forceFetchSelected: true) }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                        .frame(width: 30, height: 30)
                        .cornerRadius(8)
                }
                .buttonStyle(.plain)
                .disabled(vm.isServerStarting)
                .help("Обновить список раздач")

                if !vm.appState.combineWorkspaces {
                    Spacer()
                    ForEach(AppWorkspace.allCases) { ws in
                        workspaceIconButton(ws)
                    }
                } else {
                    Spacer()
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)

            Divider()
            HStack(spacing: 6) {
                Circle()
                    .fill(vm.isServerReady ? Color.green : (vm.appState.lazyTorrServerStart && !vm.isServerStarting ? Color.blue : Color.orange))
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
        .navigationSplitViewColumnWidth(min: 315, ideal: 335, max: 390)
    }

    // иконка профиля yummyanime в сайдбаре с компактным поповером
    private var profileIconButton: some View {
        let profile = vm.appState.yummyProfile
        return Button {
            showProfilePopover.toggle()
        } label: {
            ZStack(alignment: .bottomTrailing) {
                if profile.isConnected, let urlStr = profile.avatarURL, let url = URL(string: urlStr) {
                    CachedPosterView(url: url)
                        .frame(width: 24, height: 24)
                        .clipShape(Circle())
                } else {
                    Image(systemName: profile.isConnected ? "person.crop.circle.fill" : "person.crop.circle")
                        .font(.system(size: 18))
                        .foregroundStyle(profile.isConnected ? Color.accentColor : .secondary)
                        .frame(width: 24, height: 24)
                }

                if profile.isConnected {
                    Circle()
                        .fill(Color.green)
                        .frame(width: 7, height: 7)
                        .overlay(Circle().stroke(AppPalette.sidebar, lineWidth: 1))
                }
            }
            .frame(width: 34, height: 32)
            .background(showProfilePopover ? Color.primary.opacity(0.08) : Color.clear)
            .cornerRadius(8)
        }
        .buttonStyle(.plain)
        .help(profile.isConnected ? "Профиль YummyAnime: \(profile.nickname)" : "Подключить профиль YummyAnime")
        .popover(isPresented: $showProfilePopover, arrowEdge: .trailing) {
            YummyProfilePopoverView(vm: vm)
        }
    }

    // кнопка пространства только с иконкой без подписи
    private func workspaceIconButton(_ ws: AppWorkspace) -> some View {
        let isActive = (vm.appState.activeWorkspace == ws)
        return Button {
            withAnimation(.easeInOut(duration: 0.16)) {
                vm.setWorkspace(ws)
            }
        } label: {
            ZStack {
                if ws == .yummyanime {
                    RoundedRectangle(cornerRadius: 7)
                        .fill(isActive ? Color(red: 0.90, green: 0.28, blue: 0.42) : Color.secondary.opacity(0.18))
                        .frame(width: 24, height: 24)
                    Text("Y")
                        .font(.system(size: 13, weight: .heavy, design: .rounded))
                        .foregroundStyle(isActive ? .white : .secondary)
                } else {
                    RoundedRectangle(cornerRadius: 7)
                        .fill(isActive ? Color.accentColor : Color.secondary.opacity(0.18))
                        .frame(width: 24, height: 24)
                    Image(systemName: "arrow.down.circle.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(isActive ? .white : .secondary)
                }
            }
            .frame(width: 38, height: 32)
            .background(isActive ? Color.primary.opacity(0.08) : Color.clear)
            .cornerRadius(8)
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(isActive ? Color.secondary.opacity(0.35) : Color.clear, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .help(ws.title)
    }

    // карточка тайтла пространства yummyanime в сайдбаре с папкой в стиле arc
    private func yummySidebarRow(_ entry: YummyLibraryEntry) -> some View {
        let isOpened: Bool = {
            if case .online(let animeId, _, _) = vm.detailSection {
                return animeId == entry.id
            }
            return false
        }()
        let expandKey = "yummy_\(entry.status.rawValue)_\(entry.id)"
        let isExpanded = expandedFolderHashes.contains(expandKey)
        let fst = entry.status

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 9) {
                CachedPosterView(url: entry.posterURL.flatMap { URL(string: $0) }, pixelSize: 120)
                    .frame(width: 40, height: 56)
                    .clipped()
                    .cornerRadius(6)

                VStack(alignment: .leading, spacing: 4) {
                    Text(entry.title)
                        .font(.subheadline)
                        .fontWeight(.medium)
                        .lineLimit(2)

                    HStack(spacing: 6) {
                        if let score = entry.score, score > 0 {
                            Label(String(format: "%.1f", score), systemImage: "star.fill")
                                .foregroundStyle(.orange)
                        }
                        if let year = entry.year, !year.isEmpty {
                            Text(year)
                        }
                        if entry.watchedEpisodes > 0 {
                            Text("Сер. \(entry.watchedEpisodes)")
                                .foregroundStyle(statusColor(entry.status))
                        }
                    }
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                }

                Spacer()
            }
            .contentShape(Rectangle())
            .onTapGesture {
                withAnimation(vm.uiAnimation) {
                    vm.detailSection = .online(
                        animeId: entry.id,
                        title: entry.title,
                        posterURL: entry.posterURL.flatMap { URL(string: $0) }
                    )
                }
            }

            // папка статуса в стиле браузера arc только для вкладок просмотрено, планы и отложено (не для смотрю)
            if vm.activeTab == .completed || vm.activeTab == .planned || vm.activeTab == .onHold {
                VStack(alignment: .leading, spacing: 6) {
                    Button {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            if isExpanded {
                                expandedFolderHashes.remove(expandKey)
                            } else {
                                expandedFolderHashes.insert(expandKey)
                            }
                        }
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: isExpanded ? "folder.fill" : "folder")
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(statusColor(fst))
                            Text(fst.title)
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(.primary)
                            if let total = entry.totalEpisodes, total > 0 {
                                Text("\(total) сер.")
                                    .font(.system(size: 11, weight: .semibold))
                                    .monospacedDigit()
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 1)
                                    .background(statusColor(fst).opacity(0.18))
                                    .foregroundStyle(statusColor(fst))
                                    .cornerRadius(5)
                            }
                            Spacer()
                            Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(AppPalette.surfaceElevated)
                        .cornerRadius(8)
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(AppPalette.border, lineWidth: 1))
                    }
                    .buttonStyle(.plain)

                    if isExpanded {
                        HStack(spacing: 6) {
                            Button {
                                vm.detailSection = .online(
                                    animeId: entry.id,
                                    title: entry.title,
                                    posterURL: entry.posterURL.flatMap { URL(string: $0) }
                                )
                            } label: {
                                Label("Онлайн", systemImage: "play.tv")
                                    .font(.caption)
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(AppButtonStyle(variant: .primary, compact: true))

                            Button {
                                vm.searchQuery = entry.title
                                vm.detailSection = .search
                                Task { await vm.runSearch(fallbackEnglishQuery: entry.originalTitle) }
                            } label: {
                                Label("Раздачи", systemImage: "magnifyingglass")
                                    .font(.caption)
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(AppButtonStyle(variant: .secondary, compact: true))
                        }
                    }
                }
            }
        }
        .padding(9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(isOpened ? Color.accentColor.opacity(0.16) : AppPalette.surface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(isOpened ? Color.accentColor.opacity(0.5) : AppPalette.border, lineWidth: 1)
        )
        .contextMenu {
            Button {
                vm.detailSection = .online(
                    animeId: entry.id,
                    title: entry.title,
                    posterURL: entry.posterURL.flatMap { URL(string: $0) }
                )
            } label: {
                Label("Смотреть онлайн", systemImage: "play.tv")
            }
            Button {
                vm.searchQuery = entry.title
                vm.detailSection = .search
                Task { await vm.runSearch(fallbackEnglishQuery: entry.originalTitle) }
            } label: {
                Label("Найти торрент-раздачи", systemImage: "magnifyingglass")
            }
            Divider()
            Menu("Перенести в...") {
                ForEach(WatchStatus.allCases) { st in
                    Button {
                        vm.setYummyStatus(st, animeId: entry.id)
                    } label: {
                        Label(st.title, systemImage: st.systemImage)
                    }
                }
            }
            Divider()
            Button("Удалить из списка", role: .destructive) {
                vm.removeYummyEntry(animeId: entry.id)
            }
        }
    }

    private func tabButton(_ tab: LibraryTab) -> some View {
        let active = (vm.activeTab == tab)
        let count = vm.countForTab(tab)
        return Button {
            withAnimation(vm.uiAnimation) {
                vm.activeTab = tab
            }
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
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(active ? Color.accentColor.opacity(0.22) : Color.secondary.opacity(0.14))
                    .foregroundStyle(active ? Color.accentColor : .secondary)
                    .cornerRadius(5)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity)
            .background(active ? Color.accentColor.opacity(0.16) : AppPalette.surface)
            .cornerRadius(8)
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(active ? Color.accentColor.opacity(0.45) : AppPalette.border, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    // карточка в сайдбаре с постером и крупной папкой серий в стиле arc
    private func sidebarCard(_ item: TorrentItem) -> some View {
        let isSelected = (vm.detailSection == .torrent && vm.selectedTorrentHash == item.hash)
        let total = item.videoFiles.count
        let watched = vm.appState.progress[item.hash]?.watchedFileIds.count ?? 0
        let lastEp = vm.lastEpisodeNumber(torrentHash: item.hash)
        let lastSec = vm.appState.progress[item.hash]?.lastPositionSeconds
        let st = vm.status(for: item.hash)
        let ratio: Double = total > 0 ? Double(watched) / Double(total) : 0

        let folderStatus: WatchStatus? = {
            switch vm.activeTab {
            case .completed: return .completed
            case .planned: return .planned
            case .onHold: return .onHold
            case .watching, .all: return nil
            }
        }()
        let folderEpisodes = folderStatus.map { vm.episodesWithStatus($0, for: item.hash) } ?? []
        let expandKey = "\(folderStatus?.rawValue ?? "all")_\(item.hash)"
        let isExpanded = expandedFolderHashes.contains(expandKey)

        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 9) {
                // мини-постер в сайдбаре (120px даунсемплинг для плавного скролла)
                CachedPosterView(url: vm.posterURL(for: item.hash), pixelSize: 120)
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
                withAnimation(vm.uiAnimation) {
                    resetSelection()
                    vm.selectTorrent(item.hash)
                }
            }

            // крупная папка серий в стиле браузера arc (для всех вкладок)
            if let fst = folderStatus, !folderEpisodes.isEmpty {
                VStack(alignment: .leading, spacing: 7) {
                    Button {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            if isExpanded {
                                expandedFolderHashes.remove(expandKey)
                            } else {
                                expandedFolderHashes.insert(expandKey)
                            }
                        }
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: isExpanded ? "folder.fill" : "folder")
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(statusColor(fst))
                            Text("\(fst.title)")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(.primary)
                            Text("\(folderEpisodes.count)")
                                .font(.system(size: 11, weight: .semibold))
                                .monospacedDigit()
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1)
                                .background(statusColor(fst).opacity(0.18))
                                .foregroundStyle(statusColor(fst))
                                .cornerRadius(5)
                            Spacer()
                            Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(AppPalette.surfaceElevated)
                        .cornerRadius(8)
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(AppPalette.border, lineWidth: 1))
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
                                        .background(AppPalette.input)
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
                .fill(isSelected ? Color.accentColor.opacity(0.16) : AppPalette.surface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(isSelected ? Color.accentColor.opacity(0.5) : AppPalette.border, lineWidth: 1)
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
            .buttonStyle(AppButtonStyle(variant: .secondary, compact: true))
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
                Divider()
                episodesList(torrent)
                    .safeAreaInset(edge: .bottom, spacing: 0) {
                        if isSelectionMode {
                            VStack(spacing: 0) {
                                Divider()
                                bulkActionBar(torrent)
                            }
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                        }
                    }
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

        return VStack(alignment: .leading, spacing: 14) {
            // шапка тайтла с баннером без тяжелого блюра (по мотивам seanime)
            ZStack(alignment: .leading) {
                if let pUrl = vm.posterURL(for: torrent.hash) {
                    CachedPosterView(url: pUrl)
                        .frame(height: 148)
                        .frame(maxWidth: .infinity)
                        .clipped()
                        .opacity(0.18)
                }
                LinearGradient(
                    colors: [
                        AppPalette.surface.opacity(0.92),
                        AppPalette.surface.opacity(0.75),
                        AppPalette.canvas.opacity(0.96)
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )

                HStack(alignment: .center, spacing: 16) {
                    CachedPosterView(url: vm.posterURL(for: torrent.hash))
                        .frame(width: 78, height: 112)
                        .clipped()
                        .cornerRadius(10)
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.primary.opacity(0.12), lineWidth: 1))

                    VStack(alignment: .leading, spacing: 8) {
                        Text(torrent.displayTitle)
                            .font(.title2)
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
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4)
                                .background(statusColor(currentStatus).opacity(0.16))
                                .foregroundStyle(statusColor(currentStatus))
                                .cornerRadius(7)
                            }
                            .menuStyle(.borderlessButton)
                            .fixedSize()

                            ForEach(badges, id: \.self) { badge in
                                Text(badge)
                                    .font(.system(size: 10, weight: .bold))
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3)
                                    .background(Color.primary.opacity(0.08))
                                    .foregroundStyle(.primary)
                                    .cornerRadius(6)
                            }
                        }

                        HStack(spacing: 8) {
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
                                .buttonStyle(AppButtonStyle(variant: .primary, compact: true))
                                .disabled(isLoading)
                            }

                            Button {
                                vm.openOnlinePlayer(forTitle: torrent.displayTitle, posterURL: vm.posterURL(for: torrent.hash))
                            } label: {
                                Label("Онлайн", systemImage: "play.tv")
                            }
                            .buttonStyle(AppButtonStyle(variant: .secondary, compact: true))
                            .help("Открыть встроенный онлайн-плеер YummyAnime")
                        }
                    }

                    Spacer(minLength: 0)
                }
                .padding(16)
            }
            .frame(height: 148)
            .background(AppPalette.surface)
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(AppPalette.border, lineWidth: 1))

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
                .background(AppPalette.input)
                .cornerRadius(8)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(AppPalette.border))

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
                .background(AppPalette.input)
                .cornerRadius(8)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(AppPalette.border))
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
                .buttonStyle(AppButtonStyle(variant: isSelectionMode ? .primary : .secondary, compact: true))
                .help("Выделить серии стаком и перенести в нужную вкладку")
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 14)
        .padding(.bottom, 12)
        .background(AppPalette.canvas)
    }

    // окно ручного ввода минуты и секунды для закладки
    // плавающая нижняя панель массового выделения (не сдвигает скролл, ровные кнопки в 1 строку)
    private func bulkActionBar(_ torrent: TorrentItem) -> some View {
        let totalSelected = selectedFileIds.count + selectedEpisodes.count
        return VStack(spacing: 8) {
            HStack(spacing: 12) {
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
                .buttonStyle(AppButtonStyle(variant: .secondary, compact: true))

                Text("Выбрано: \(totalSelected)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                Spacer()

                Toggle("И перенести тайтл", isOn: $bulkMoveTorrentToo)
                    .toggleStyle(AppCheckboxToggleStyle())
                    .font(.subheadline)
                    .lineLimit(1)
            }

            HStack(spacing: 8) {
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
                            .lineLimit(1)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(AppButtonStyle(variant: .secondary, compact: false))
                    .disabled(totalSelected == 0)
                    .opacity(totalSelected == 0 ? 0.55 : 1.0)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(AppPalette.surface)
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

                if vm.appState.showTimecodesButton && file.isMultiEpisodePack && cachedDur == nil {
                    Button {
                        Task { await vm.probeFileDuration(hash: torrent.hash, fileId: file.id) }
                    } label: {
                        if isProbing {
                            ProgressView().controlSize(.small)
                        } else {
                            Label("Таймкоды", systemImage: "clock.arrow.circlepath")
                        }
                    }
                    .buttonStyle(AppButtonStyle(variant: .secondary, compact: true))
                    .disabled(isProbing || vm.isServerStarting)
                }

                Menu {
                    fileContextItems(torrent: torrent, file: file)
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.primary.opacity(0.85))
                        .frame(width: 32, height: 30)
                        .background(
                            LinearGradient(
                                colors: [AppPalette.surfaceElevated, AppPalette.surface],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .cornerRadius(8)
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(AppPalette.borderHover, lineWidth: 1))
                        .shadow(color: .black.opacity(0.28), radius: 2, y: 1)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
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
                .buttonStyle(AppButtonStyle(variant: .primary, compact: true))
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
                                        if st == .completed {
                                            Image(systemName: "checkmark.circle.fill")
                                                .font(.system(size: 10, weight: .bold))
                                                .foregroundStyle(AppPalette.completedCheck)
                                        } else {
                                            Image(systemName: st == .planned ? "bookmark.fill" : (st == .onHold ? "pause.fill" : "play.fill"))
                                                .font(.system(size: 8, weight: .bold))
                                                .foregroundStyle(statusColor(st))
                                        }
                                    }
                                    Text("Сер. \(ep)")
                                        .font(.system(size: 11, weight: (isPicked || isCurrentWatching) ? .bold : .semibold))
                                    if isSelectionMode && epSt == .completed {
                                        Image(systemName: "checkmark.circle.fill")
                                            .font(.system(size: 9, weight: .bold))
                                            .foregroundStyle(AppPalette.completedCheck)
                                    }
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
                                (epSt.map { statusColor($0).opacity(0.12) } ?? AppPalette.input)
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
                                Label("Смотреть с \(vm.formatMinute(savedSec ?? startSec))", systemImage: "play.fill")
                            }
                            Divider()
                            ForEach(WatchStatus.allCases) { st in
                                Button {
                                    vm.setEpisodeStatus(st, torrentHash: torrent.hash, fileId: file.id, episode: ep)
                                } label: {
                                    Label(st.title, systemImage: epSt == st ? "checkmark" : st.systemImage)
                                }
                            }
                            if epSt != nil || savedSec != nil || lastEp == ep {
                                Button {
                                    vm.clearEpisodeStatus(torrentHash: torrent.hash, episode: ep)
                                } label: {
                                    Label("Сбросить статус", systemImage: "xmark.circle")
                                }
                            }
                            Divider()
                            Button {
                                vm.markEpisodesUpTo(torrent: torrent, targetEpisode: ep)
                            } label: {
                                Label("Просмотрено до серии \(ep)", systemImage: "checkmark.circle.badge.plus")
                            }
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(isFileSelected ? Color.accentColor.opacity(0.16) : (isLast ? Color.accentColor.opacity(0.08) : AppPalette.surface))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke((isFileSelected || isLast) ? Color.accentColor.opacity(0.45) : AppPalette.border, lineWidth: 1)
        )
        .contextMenu {
            fileContextItems(torrent: torrent, file: file)
        }
    }

    @ViewBuilder
    private func fileContextItems(torrent: TorrentItem, file: TorrentFileStat) -> some View {
        let currentSt = vm.fileStatus(torrentHash: torrent.hash, fileId: file.id)
        ForEach(WatchStatus.allCases) { st in
            Button {
                vm.setFileStatus(st, torrentHash: torrent.hash, fileId: file.id)
            } label: {
                Label(st.title, systemImage: currentSt == st ? "checkmark" : st.systemImage)
            }
        }
        if currentSt != nil {
            Button {
                vm.clearFileStatus(torrent: torrent, file: file)
            } label: {
                Label("Сбросить статус", systemImage: "xmark.circle")
            }
        }
        if let (_, endEp) = file.episodeRange {
            Divider()
            Button {
                vm.markEpisodesUpTo(torrent: torrent, targetEpisode: endEp)
            } label: {
                Label("Просмотрено до серии \(endEp)", systemImage: "checkmark.circle.badge.plus")
            }
        }
        Divider()
        Button {
            isSelectionMode = true
            selectedFileIds.insert(file.id)
        } label: {
            Label("Выбрать несколько", systemImage: "checklist")
        }
    }

    private func statusColor(_ st: WatchStatus) -> Color {
        AppPalette.statusColor(st)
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
