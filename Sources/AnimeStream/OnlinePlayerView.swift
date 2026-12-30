import AppKit
import SwiftUI
import WebKit

// встроенный онлайн-плеер yummyanime (kodik / alloha) с выбором озвучки и серий
struct OnlinePlayerInlineView: View {
    @ObservedObject var vm: AppViewModel
    let animeId: Int
    let title: String
    let posterURL: URL?

    @State private var videos: [YummyVideoItem] = []
    @State private var isLoading: Bool = true
    @State private var selectedPlayer: String = ""
    @State private var selectedDubbing: String = ""
    @State private var selectedVideoId: Int? = nil
    @State private var availablePlayers: [String] = []
    @State private var availableDubbings: [String] = []
    @State private var filteredEpisodes: [YummyVideoItem] = []

    private var activeVideo: YummyVideoItem? {
        if let id = selectedVideoId, let found = filteredEpisodes.first(where: { $0.id == id }) {
            return found
        }
        return filteredEpisodes.first
    }

    var body: some View {
        VStack(spacing: 0) {
            // шапка онлайн-плеера
            HStack(spacing: 12) {
                Button {
                    vm.detailSection = vm.selectedTorrent != nil ? .torrent : .home
                } label: {
                    Label("Назад", systemImage: "chevron.left")
                }
                .buttonStyle(AppButtonStyle(variant: .secondary, compact: true))

                if let posterURL {
                    CachedPosterView(url: posterURL)
                        .frame(width: 28, height: 38)
                        .clipped()
                        .cornerRadius(4)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.headline)
                        .lineLimit(1)
                    if let active = activeVideo {
                        Text("Онлайн YummyAnime - \(active.player) - \(active.dubbing) - Серия \(active.episodeNumber)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    } else {
                        Text("Онлайн-плеер YummyAnime")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer()

                if let active = activeVideo, let url = URL(string: active.iframeURL) {
                    Button {
                        NSWorkspace.shared.open(url)
                    } label: {
                        Label("В браузере", systemImage: "safari")
                    }
                    .buttonStyle(AppButtonStyle(variant: .secondary, compact: true))
                }
            }
            .padding(12)

            Divider()

            if isLoading {
                VStack(spacing: 10) {
                    ProgressView()
                    Text("Загружаю список озвучек и серий с YummyAnime...")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if videos.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "play.slash")
                        .font(.system(size: 32))
                        .foregroundStyle(.secondary)
                    Text("Для этого аниме нет онлайн-плееров на YummyAnime")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Button("Искать торрент-раздачи") {
                        vm.searchQuery = title
                        vm.detailSection = .search
                        Task { await vm.runSearch() }
                    }
                    .buttonStyle(AppButtonStyle(variant: .primary))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                // панель выбора плеера, озвучки и навигации по сериям
                HStack(spacing: 10) {
                    if availablePlayers.count > 1 {
                        Picker("Плеер", selection: $selectedPlayer) {
                            ForEach(availablePlayers, id: \.self) { p in
                                Text(p).tag(p)
                            }
                        }
                        .frame(maxWidth: 180)
                        .onChange(of: selectedPlayer) { _ in
                            syncDubbingAndEpisode()
                        }
                    }

                    if !availableDubbings.isEmpty {
                        Picker("Озвучка", selection: $selectedDubbing) {
                            ForEach(availableDubbings, id: \.self) { d in
                                Text(d).tag(d)
                            }
                        }
                        .frame(maxWidth: 240)
                        .onChange(of: selectedDubbing) { _ in
                            syncEpisodeForCurrentFilter()
                        }
                    }

                    Spacer()

                    if let active = activeVideo,
                       let idx = filteredEpisodes.firstIndex(where: { $0.id == active.id }) {
                        HStack(spacing: 6) {
                            Button {
                                if idx > 0 { selectedVideoId = filteredEpisodes[idx - 1].id }
                            } label: {
                                Image(systemName: "chevron.left")
                            }
                            .buttonStyle(AppButtonStyle(variant: .secondary, compact: true))
                            .disabled(idx == 0)

                            Text("Серия \(active.episodeNumber) из \(filteredEpisodes.count)")
                                .font(.caption)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)

                            Button {
                                if idx + 1 < filteredEpisodes.count { selectedVideoId = filteredEpisodes[idx + 1].id }
                            } label: {
                                Image(systemName: "chevron.right")
                            }
                            .buttonStyle(AppButtonStyle(variant: .secondary, compact: true))
                            .disabled(idx + 1 >= filteredEpisodes.count)
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(AppPalette.surface)

                Divider()

                // область встроенного видеоплеера
                if let active = activeVideo, let iframeURL = URL(string: active.iframeURL) {
                    EmbedPlayerWebView(url: iframeURL)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Color.black)
                }

                Divider()

                // лента выбора серий внизу
                ScrollView(.horizontal, showsIndicators: true) {
                    HStack(spacing: 6) {
                        ForEach(filteredEpisodes) { ep in
                            let isSelected = (ep.id == activeVideo?.id)
                            Button {
                                selectedVideoId = ep.id
                            } label: {
                                Text("Сер. \(ep.episodeNumber)")
                                    .font(.caption)
                                    .fontWeight(isSelected ? .semibold : .regular)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(isSelected ? Color.accentColor : Color(nsColor: .controlBackgroundColor))
                                    .foregroundStyle(isSelected ? .white : .primary)
                                    .cornerRadius(6)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 6)
                                            .stroke(isSelected ? Color.accentColor : Color.secondary.opacity(0.2), lineWidth: 1)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                }
                .frame(height: 48)
                .background(AppPalette.canvas)
            }
        }
        .task(id: animeId) {
            isLoading = true
            let loaded = await MetadataClient.shared.fetchYummyVideos(animeId: animeId)
            videos = loaded
            rebuildPlayers()
            if let preferredPlayer = availablePlayers.first(where: { $0.localizedCaseInsensitiveContains("kodik") }) ?? availablePlayers.first {
                selectedPlayer = preferredPlayer
            } else {
                selectedPlayer = ""
            }
            syncDubbingAndEpisode()
            isLoading = false
        }
    }

    private func rebuildPlayers() {
        var seen = Set<String>()
        var list: [String] = []
        for v in videos where seen.insert(v.player).inserted {
            list.append(v.player)
        }
        availablePlayers = list
    }

    private func syncDubbingAndEpisode() {
        var seen = Set<String>()
        var dubs: [String] = []
        for v in videos where (selectedPlayer.isEmpty || v.player == selectedPlayer) && seen.insert(v.dubbing).inserted {
            dubs.append(v.dubbing)
        }
        availableDubbings = dubs

        if !dubs.contains(selectedDubbing) {
            selectedDubbing = dubs.first(where: { $0.localizedCaseInsensitiveContains("deep") || $0.localizedCaseInsensitiveContains("anilibria") })
                ?? dubs.first
                ?? ""
        }
        syncEpisodeForCurrentFilter()
    }

    private func syncEpisodeForCurrentFilter() {
        let currentNum = activeVideo?.episodeNumber
        let matching = videos.filter { v in
            (selectedPlayer.isEmpty || v.player == selectedPlayer) &&
            (selectedDubbing.isEmpty || v.dubbing == selectedDubbing)
        }
        var seenNum = Set<String>()
        let eps = matching
            .sorted { $0.episodeSortKey < $1.episodeSortKey }
            .filter { seenNum.insert($0.episodeNumber).inserted }
        filteredEpisodes = eps

        if let num = currentNum, let same = eps.first(where: { $0.episodeNumber == num }) {
            selectedVideoId = same.id
        } else {
            selectedVideoId = eps.first?.id
        }
    }
}

// обертка wkwebview для iframe плееров (kodik, alloha, cvh) с контекстом yummyani.me
struct EmbedPlayerWebView: NSViewRepresentable {
    let url: URL

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.preferences.isElementFullscreenEnabled = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.defaultWebpagePreferences.allowsContentJavaScript = true

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.customUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"
        webView.setValue(false, forKey: "drawsBackground")
        load(url, in: webView, coordinator: context.coordinator)
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        if context.coordinator.lastURL != url {
            load(url, in: webView, coordinator: context.coordinator)
        }
    }

    static func dismantleNSView(_ webView: WKWebView, coordinator: Coordinator) {
        webView.stopLoading()
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
        webView.loadHTMLString("", baseURL: nil)
    }

    private func load(_ url: URL, in webView: WKWebView, coordinator: Coordinator) {
        coordinator.lastURL = url
        let safeURL = url.absoluteString
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "\"", with: "&quot;")
        let html = """
        <!DOCTYPE html>
        <html>
        <head>
        <meta charset="utf-8">
        <meta name="referrer" content="origin">
        <style>
          html, body { margin: 0; padding: 0; width: 100%; height: 100%; background: #000; overflow: hidden; }
          iframe { border: 0; width: 100%; height: 100%; display: block; }
        </style>
        </head>
        <body>
          <iframe src="\(safeURL)" allow="autoplay; fullscreen; encrypted-media; picture-in-picture" allowfullscreen webkitallowfullscreen referrerpolicy="origin"></iframe>
        </body>
        </html>
        """
        webView.loadHTMLString(html, baseURL: URL(string: "https://old.yummyani.me/"))
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        var lastURL: URL?

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
        ) {
            // разрешаем все переходы внутри iframe, но блокируем увод главного окна на youtube/рекламу
            if let target = navigationAction.targetFrame, !target.isMainFrame {
                decisionHandler(.allow)
                return
            }
            if let host = navigationAction.request.url?.host?.lowercased(),
               host.contains("yummyani.me") || host.contains("yani.tv") {
                decisionHandler(.allow)
                return
            }
            if navigationAction.request.url?.scheme == "about" {
                decisionHandler(.allow)
                return
            }
            decisionHandler(.cancel)
        }

        func webView(
            _ webView: WKWebView,
            createWebViewWith configuration: WKWebViewConfiguration,
            for navigationAction: WKNavigationAction,
            windowFeatures: WKWindowFeatures
        ) -> WKWebView? {
            // блокируем рекламные всплывающие окна из iframe
            return nil
        }
    }
}
