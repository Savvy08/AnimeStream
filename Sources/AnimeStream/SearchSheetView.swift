import SwiftUI
import UniformTypeIdentifiers

// встроенный экран поиска и добавления раздач (без модального окна)
struct SearchInlineView: View {
    @ObservedObject var vm: AppViewModel
    @State private var showFileImporter: Bool = false
    @State private var expandedCard: ShikimoriAnime?

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                // шапка раздела поиска
                HStack(spacing: 12) {
                    if vm.selectedTorrent != nil {
                        Button {
                            vm.detailSection = .torrent
                        } label: {
                            Label("Назад", systemImage: "chevron.left")
                        }
                        .buttonStyle(.bordered)
                    }
                    Text("Поиск и добавление")
                        .font(.title3)
                        .fontWeight(.semibold)
                    Spacer()
                }
                .padding(14)

                Divider()

                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        // строка поиска
                        HStack(spacing: 8) {
                            HStack(spacing: 6) {
                                Image(systemName: "magnifyingglass")
                                    .foregroundStyle(.secondary)
                                TextField("Название аниме, качество, озвучка...", text: $vm.searchQuery)
                                    .textFieldStyle(.plain)
                                    .font(.body)
                                    .onSubmit {
                                        Task { await vm.runSearch() }
                                    }
                                if !vm.searchQuery.isEmpty {
                                    Button {
                                        vm.searchQuery = ""
                                    } label: {
                                        Image(systemName: "xmark.circle.fill")
                                            .foregroundStyle(.secondary)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .background(Color(nsColor: .controlBackgroundColor))
                            .cornerRadius(8)
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.secondary.opacity(0.25)))

                            Button {
                                Task { await vm.runSearch() }
                            } label: {
                                if vm.isSearching {
                                    ProgressView().controlSize(.small)
                                        .frame(minWidth: 68)
                                } else {
                                    Text("Найти")
                                        .fontWeight(.medium)
                                        .frame(minWidth: 68)
                                }
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.large)
                            .disabled(vm.isSearching)
                        }

                        // карточки аниме из shikimori
                        if !vm.animeCards.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("Аниме (нажми на карточку для деталей и добавления в планы)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 12) {
                                        ForEach(vm.animeCards) { card in
                                            animeCardCell(card)
                                                .onTapGesture {
                                                    withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                                                        expandedCard = card
                                                    }
                                                }
                                        }
                                    }
                                    .padding(.vertical, 2)
                                }
                            }
                        }

                        // результаты поиска раздач
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Найденные раздачи")
                                .font(.subheadline)
                                .fontWeight(.semibold)

                            if vm.searchResults.isEmpty {
                                VStack(spacing: 8) {
                                    Image(systemName: vm.isSearching ? "magnifyingglass" : "tray")
                                        .font(.title2)
                                        .foregroundStyle(.secondary)
                                    Text(vm.isSearching ? "Ищу раздачи на NNM-Club, Rutor и Nyaa..." : "Введи название аниме сверху или добавь magnet / .torrent ниже")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 36)
                                .background(RoundedRectangle(cornerRadius: 10).fill(Color(nsColor: .controlBackgroundColor).opacity(0.6)))
                                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.secondary.opacity(0.14)))
                            } else {
                                LazyVStack(spacing: 8) {
                                    ForEach(vm.searchResults) { res in
                                        HStack(spacing: 12) {
                                            VStack(alignment: .leading, spacing: 4) {
                                                Text(res.title)
                                                    .font(.subheadline)
                                                    .fontWeight(.medium)
                                                    .lineLimit(2)
                                                HStack(spacing: 10) {
                                                    Text(res.source)
                                                        .fontWeight(.semibold)
                                                        .padding(.horizontal, 6)
                                                        .padding(.vertical, 2)
                                                        .background(Color.accentColor.opacity(0.14))
                                                        .foregroundStyle(Color.accentColor)
                                                        .cornerRadius(4)
                                                    if !res.size.isEmpty { Text(res.size) }
                                                    Label("\(res.seeders)", systemImage: "arrow.up")
                                                        .foregroundStyle(res.seeders > 0 ? .green : .secondary)
                                                }
                                                .font(.caption2)
                                                .foregroundStyle(.secondary)
                                            }
                                            Spacer()
                                            Button {
                                                Task {
                                                    await vm.addFromMagnet(res.magnet, title: res.title)
                                                    vm.detailSection = .torrent
                                                }
                                            } label: {
                                                Label("Добавить", systemImage: "plus")
                                            }
                                            .buttonStyle(.borderedProminent)
                                            .controlSize(.small)
                                        }
                                        .padding(12)
                                        .background(RoundedRectangle(cornerRadius: 10).fill(Color(nsColor: .controlBackgroundColor).opacity(0.7)))
                                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.secondary.opacity(0.14)))
                                    }
                                }
                            }
                        }

                        // блок прямой ссылки или .torrent файла
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Добавить вручную (magnet-ссылка или .torrent файл)")
                                .font(.subheadline)
                                .fontWeight(.semibold)

                            HStack(spacing: 8) {
                                TextField("Вставь magnet:?xt=... или ссылку на .torrent", text: $vm.magnetInput)
                                    .textFieldStyle(.roundedBorder)
                                Button("Добавить") {
                                    Task {
                                        await vm.addFromMagnet()
                                        vm.detailSection = .torrent
                                    }
                                }
                                .buttonStyle(.borderedProminent)
                                .disabled(vm.magnetInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !vm.isServerReady)

                                Button {
                                    showFileImporter = true
                                } label: {
                                    Label("Выбрать .torrent", systemImage: "doc.badge.plus")
                                }
                                .buttonStyle(.bordered)
                                .disabled(!vm.isServerReady)
                            }
                        }
                        .padding(14)
                        .background(RoundedRectangle(cornerRadius: 10).fill(Color(nsColor: .controlBackgroundColor).opacity(0.6)))
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.secondary.opacity(0.14)))
                    }
                    .padding(18)
                }
            }

            // увеличенная карточка по клику
            if let card = expandedCard {
                expandedCardOverlay(card)
                    .transition(.opacity.combined(with: .scale(scale: 0.92)))
                    .zIndex(10)
            }
        }
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: [UTType(filenameExtension: "torrent") ?? .data],
            allowsMultipleSelection: false
        ) { result in
            if case .success(let urls) = result, let url = urls.first {
                Task {
                    await vm.uploadTorrentFile(url: url)
                    vm.detailSection = .torrent
                }
            }
        }
    }

    private func animeCardCell(_ card: ShikimoriAnime) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            ZStack(alignment: .topTrailing) {
                CachedPosterView(url: card.previewURL)
                    .frame(width: 96, height: 136)
                    .clipped()
                    .cornerRadius(8)

                if let score = card.score, score != "0.0", !score.isEmpty {
                    Text(score)
                        .font(.system(size: 10, weight: .semibold))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(Color.black.opacity(0.75))
                        .foregroundStyle(.white)
                        .cornerRadius(4)
                        .padding(5)
                }
            }

            Text(card.displayTitle)
                .font(.caption)
                .fontWeight(.medium)
                .lineLimit(2)
                .frame(width: 96, alignment: .leading)
        }
        .contentShape(Rectangle())
    }

    private func expandedCardOverlay(_ card: ShikimoriAnime) -> some View {
        ZStack {
            Color.black.opacity(0.55)
                .ignoresSafeArea()
                .onTapGesture {
                    withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                        expandedCard = nil
                    }
                }

            HStack(alignment: .top, spacing: 16) {
                CachedPosterView(url: card.originalURL)
                    .frame(width: 190, height: 270)
                    .clipped()
                    .cornerRadius(10)

                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .top) {
                        Text(card.displayTitle)
                            .font(.title3)
                            .fontWeight(.semibold)
                            .lineLimit(3)
                        Spacer()
                        Button {
                            withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                                expandedCard = nil
                            }
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.title3)
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }

                    if card.name != card.displayTitle {
                        Text(card.name)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }

                    HStack(spacing: 10) {
                        if let score = card.score, score != "0.0" {
                            Label(score, systemImage: "star.fill")
                                .foregroundStyle(.orange)
                        }
                        if !card.yearText.isEmpty {
                            Label(card.yearText, systemImage: "calendar")
                        }
                        if !card.episodesText.isEmpty {
                            Label(card.episodesText, systemImage: "film")
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)

                    if let kind = card.kind, !kind.isEmpty {
                        Text("Формат: \(kind.uppercased())")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    HStack(spacing: 8) {
                        Button {
                            vm.searchQuery = card.displayTitle
                            withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                                expandedCard = nil
                            }
                            Task { await vm.runSearch(fallbackEnglishQuery: card.name) }
                        } label: {
                            Label("Искать раздачи", systemImage: "magnifyingglass")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)

                        let planned = vm.isPlanned(animeId: card.id)
                        Button {
                            vm.togglePlan(anime: card)
                        } label: {
                            Label(planned ? "В планах" : "В планы", systemImage: planned ? "bookmark.fill" : "bookmark")
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .frame(height: 270)
            }
            .padding(16)
            .frame(width: 520)
            .background(Color(nsColor: .windowBackgroundColor))
            .cornerRadius(14)
            .shadow(color: .black.opacity(0.35), radius: 24, y: 10)
        }
    }
}
