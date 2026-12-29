import SwiftUI

// главная витрина карточек по мотивам seanime (чистая палитра, 60 fps скролл)
struct HomeShowcaseView: View {
    @ObservedObject var vm: AppViewModel
    @State private var selectedFilter: LibraryTab = .watching
    @State private var visibleLimit: Int = 40

    private let gridColumns = [
        GridItem(.adaptive(minimum: 164, maximum: 164), spacing: 14, alignment: .top)
    ]

    private let filterOptions: [LibraryTab] = [.watching, .planned, .onHold, .completed, .all]

    private var showTorrents: Bool {
        vm.appState.combineWorkspaces || vm.appState.activeWorkspace == .torrents
    }

    private var showYummy: Bool {
        vm.appState.combineWorkspaces || vm.appState.activeWorkspace == .yummyanime
    }

    private var workspaceTitle: String {
        if vm.appState.combineWorkspaces { return "Главная" }
        return vm.appState.activeWorkspace == .torrents ? "Торренты" : "YummyAnime"
    }

    var body: some View {
        let watchingTorrents = showTorrents ? vm.filteredTorrents(for: .watching) : []
        let watchingYummy = showYummy ? vm.filteredYummyEntries(for: .watching) : []
        let filteredTorrents = showTorrents ? vm.filteredTorrents(for: selectedFilter) : []
        let filteredYummy = showYummy ? vm.filteredYummyEntries(for: selectedFilter) : []
        let totalInFilter = filteredTorrents.count + filteredYummy.count
        let displayedYummy = Array(filteredYummy.prefix(max(0, visibleLimit - filteredTorrents.count)))

        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                // шапка витрины
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(workspaceTitle)
                            .font(.title2)
                            .fontWeight(.semibold)
                        Text(totalInFilter == 0 ? "В разделе «\(selectedFilter.title)» пусто" : "\(selectedFilter.title): \(totalInFilter)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()

                    Button {
                        vm.detailSection = .search
                    } label: {
                        Label("Найти аниме", systemImage: "magnifyingglass")
                    }
                    .buttonStyle(AppButtonStyle(variant: .primary, compact: true))
                }

                // секция продолжить просмотр
                if !watchingTorrents.isEmpty || !watchingYummy.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Продолжить просмотр")
                            .font(.headline)
                            .fontWeight(.semibold)

                        ScrollView(.horizontal, showsIndicators: false) {
                            LazyHStack(spacing: 12) {
                                ForEach(watchingTorrents) { item in
                                    ContinueCardView(
                                        title: item.displayTitle,
                                        posterURL: vm.posterURL(for: item.hash),
                                        subtitle: continueTorrentSubtitle(item),
                                        accentColor: .accentColor,
                                        progressRatio: torrentProgress(item),
                                        scoreText: nil
                                    ) {
                                        vm.selectTorrent(item.hash)
                                    }
                                }
                                ForEach(watchingYummy.prefix(16)) { entry in
                                    ContinueCardView(
                                        title: entry.title,
                                        posterURL: entry.posterURL.flatMap { URL(string: $0) },
                                        subtitle: entry.year.map { "Онлайн - \($0)" } ?? "Онлайн",
                                        accentColor: AppPalette.yummyAccent,
                                        progressRatio: nil,
                                        scoreText: entry.score.flatMap { $0 > 0 ? String(format: "%.1f", $0) : nil }
                                    ) {
                                        vm.detailSection = .online(
                                            animeId: entry.id,
                                            title: entry.title,
                                            posterURL: entry.posterURL.flatMap { URL(string: $0) }
                                        )
                                    }
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }

                // витрина с фильтром статусов (по умолчанию - только «Смотрю»)
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 10) {
                        Text("Витрина")
                            .font(.headline)
                            .fontWeight(.semibold)

                        Spacer()

                        HStack(spacing: 4) {
                            ForEach(filterOptions) { tab in
                                let isSelected = (selectedFilter == tab)
                                Button {
                                    withAnimation(vm.uiAnimation) {
                                        selectedFilter = tab
                                        visibleLimit = 40
                                    }
                                } label: {
                                    Text(tab.title)
                                        .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .background(isSelected ? Color.accentColor.opacity(0.18) : AppPalette.surface)
                                        .foregroundStyle(isSelected ? Color.accentColor : .secondary)
                                        .cornerRadius(7)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 7)
                                                .stroke(isSelected ? Color.accentColor.opacity(0.45) : AppPalette.border, lineWidth: 1)
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    if filteredTorrents.isEmpty && filteredYummy.isEmpty {
                        emptyShowcase
                    } else {
                        LazyVGrid(columns: gridColumns, spacing: 14) {
                            ForEach(filteredTorrents) { item in
                                let st = vm.status(for: item.hash)
                                let ep = vm.lastEpisodeNumber(torrentHash: item.hash)
                                PosterTileCard(
                                    title: item.displayTitle,
                                    subtitle: nil,
                                    posterURL: vm.posterURL(for: item.hash),
                                    statusText: st.title,
                                    statusColor: AppPalette.statusColor(st),
                                    rightBadgeText: ep.map { "Сер. \($0)" },
                                    rightBadgeColor: .accentColor
                                ) {
                                    vm.selectTorrent(item.hash)
                                }
                            }
                            ForEach(displayedYummy) { entry in
                                PosterTileCard(
                                    title: entry.title,
                                    subtitle: entry.year,
                                    posterURL: entry.posterURL.flatMap { URL(string: $0) },
                                    statusText: entry.status.title,
                                    statusColor: AppPalette.statusColor(entry.status),
                                    rightBadgeText: entry.score.flatMap { $0 > 0 ? String(format: "%.1f", $0) : nil },
                                    rightBadgeColor: .orange
                                ) {
                                    withAnimation(vm.uiAnimation) {
                                        vm.detailSection = .online(
                                            animeId: entry.id,
                                            title: entry.title,
                                            posterURL: entry.posterURL.flatMap { URL(string: $0) }
                                        )
                                    }
                                }
                            }
                        }
                        .animation(vm.uiAnimation, value: selectedFilter)

                        if totalInFilter > visibleLimit {
                            HStack {
                                Spacer()
                                Button("Показать еще (\(min(40, totalInFilter - visibleLimit)) из \(totalInFilter - visibleLimit))") {
                                    visibleLimit += 40
                                }
                                .buttonStyle(AppButtonStyle(variant: .secondary, compact: true))
                                Spacer()
                            }
                            .padding(.top, 6)
                        }
                    }
                }
            }
            .padding(.horizontal, 22)
            .padding(.top, 14)
            .padding(.bottom, 22)
        }
        .background(AppPalette.canvas)
        .ignoresSafeArea(.container, edges: .top)
    }

    private func continueTorrentSubtitle(_ item: TorrentItem) -> String {
        if let ep = vm.lastEpisodeNumber(torrentHash: item.hash) {
            if let sec = vm.appState.progress[item.hash]?.lastPositionSeconds, sec > 0 {
                return "Серия \(ep) (\(vm.formatMinute(sec)))"
            }
            return "Серия \(ep)"
        }
        return "\(item.videoFiles.count) файлов"
    }

    private func torrentProgress(_ item: TorrentItem) -> Double? {
        let total = item.videoFiles.count
        guard total > 0 else { return nil }
        let watched = vm.appState.progress[item.hash]?.watchedFileIds.count ?? 0
        return Double(watched) / Double(total)
    }

    private var emptyShowcase: some View {
        VStack(spacing: 14) {
            Image(systemName: "sparkles.tv")
                .font(.system(size: 38))
                .foregroundStyle(.secondary)
            Text("Пока нет добавленных тайтлов")
                .font(.headline)
            Text("Открой поиск, чтобы добавить раздачу в 4K или включить онлайн-просмотр с YummyAnime.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 380)
            Button {
                vm.detailSection = .search
            } label: {
                Label("Открыть поиск", systemImage: "plus.magnifyingglass")
            }
            .buttonStyle(AppButtonStyle(variant: .primary))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 64)
        .background(RoundedRectangle(cornerRadius: 14).fill(AppPalette.surface))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(AppPalette.border, lineWidth: 1))
    }
}

// карточка продолжения без лишних перерисовок при скролле
private struct ContinueCardView: View {
    let title: String
    let posterURL: URL?
    let subtitle: String
    let accentColor: Color
    let progressRatio: Double?
    let scoreText: String?
    let onTap: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            CachedPosterView(url: posterURL, pixelSize: 160)
                .frame(width: 62, height: 90)
                .clipped()
                .cornerRadius(8)

            VStack(alignment: .leading, spacing: 6) {
                Text(title)
                    .font(.subheadline)
                    .fontWeight(.semibold)
                    .lineLimit(2)

                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(accentColor)
                    .lineLimit(1)

                Spacer(minLength: 2)

                if let ratio = progressRatio {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.primary.opacity(0.10))
                            Capsule()
                                .fill(accentColor)
                                .frame(width: max(0, geo.size.width * ratio))
                        }
                    }
                    .frame(height: 4)
                } else if let scoreText {
                    Label(scoreText, systemImage: "star.fill")
                        .font(.caption2)
                        .foregroundStyle(.orange)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(11)
        .frame(width: 288, height: 112)
        .background(RoundedRectangle(cornerRadius: 12).fill(AppPalette.surface))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(AppPalette.border, lineWidth: 1))
        .contentShape(Rectangle())
        .onTapGesture(perform: onTap)
    }
}

// вертикальная карточка с фиксированной геометрией (нулевой перерасчет layout при скролле)
private struct PosterTileCard: View {
    let title: String
    let subtitle: String?
    let posterURL: URL?
    let statusText: String
    let statusColor: Color
    let rightBadgeText: String?
    let rightBadgeColor: Color
    let onTap: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .topLeading) {
                CachedPosterView(url: posterURL, pixelSize: 300)
                    .frame(width: 148, height: 214)
                    .clipped()

                HStack {
                    Text(statusText)
                        .font(.system(size: 10, weight: .semibold))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(statusColor.opacity(0.90))
                        .foregroundStyle(.white)
                        .cornerRadius(6)
                    Spacer()
                    if let rightBadgeText {
                        Text(rightBadgeText)
                            .font(.system(size: 10, weight: .semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(Color.black.opacity(0.75))
                            .foregroundStyle(rightBadgeColor)
                            .cornerRadius(6)
                    }
                }
                .padding(7)
            }
            .frame(width: 148, height: 214)
            .cornerRadius(10)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline)
                    .fontWeight(.medium)
                    .lineLimit(2)
                    .frame(width: 148, alignment: .leading)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 148, height: 46, alignment: .topLeading)
        }
        .padding(8)
        .frame(width: 164)
        .background(RoundedRectangle(cornerRadius: 13).fill(AppPalette.surface))
        .overlay(RoundedRectangle(cornerRadius: 13).stroke(AppPalette.border, lineWidth: 1))
        .contentShape(Rectangle())
        .onTapGesture(perform: onTap)
    }
}
