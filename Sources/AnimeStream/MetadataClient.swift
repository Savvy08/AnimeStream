import Foundation

// клиент каталогов yummyanime, aniliberty и shikimori
final class MetadataClient {
    static let shared = MetadataClient()

    private let session: URLSession

    private init() {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 8
        cfg.timeoutIntervalForResource = 12
        self.session = URLSession(configuration: cfg)
    }

    // поиск карточек с выбранным провайдером и запасным фоллбэком на yummyanime
    func searchAnime(query: String, provider: MetadataProvider) async -> [ShikimoriAnime] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        let primary: [ShikimoriAnime]
        switch provider {
        case .yummyanime:
            primary = await searchYummyAnime(query: trimmed)
        case .aniliberty:
            primary = await searchAniLiberty(query: trimmed)
        case .shikimori:
            primary = await searchShikimori(query: trimmed)
        }

        if !primary.isEmpty {
            return primary
        }

        // если запасной провайдер пуст или заблокирован без vpn, пробуем yummyanime
        if provider != .yummyanime {
            AppLogger.shared.info("Провайдер \(provider.title) вернул 0 для '\(trimmed)', фоллбэк на YummyAnime")
            return await searchYummyAnime(query: trimmed)
        }
        return []
    }

    // поиск через api.yani.tv (работает без vpn)
    func searchYummyAnime(query: String, limit: Int = 10) async -> [ShikimoriAnime] {
        var comps = URLComponents(string: "https://api.yani.tv/search")
        comps?.queryItems = [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "limit", value: String(limit))
        ]
        guard let url = comps?.url else { return [] }
        var req = URLRequest(url: url)
        req.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")
        req.setValue("application/json", forHTTPHeaderField: "Accept")

        guard let (data, resp) = try? await session.data(for: req),
              let http = resp as? HTTPURLResponse, http.statusCode == 200,
              let decoded = try? JSONDecoder().decode(YummySearchResponse.self, from: data) else {
            AppLogger.shared.warn("YummyAnime поиск '\(query)': нет ответа")
            return []
        }

        let items: [ShikimoriAnime] = decoded.response.map { item in
            let fullPoster = Self.normalizeYummyPoster(item.poster?.fullsize)
                ?? Self.normalizeYummyPoster(item.poster?.big)
                ?? Self.normalizeYummyPoster(item.poster?.medium)
            let scoreStr: String? = {
                if let avg = item.rating?.average, avg > 0 {
                    return String(format: "%.1f", avg)
                }
                if let shiki = item.rating?.shikimoriRating, shiki > 0 {
                    return String(format: "%.1f", shiki)
                }
                return nil
            }()
            let yearStr = item.year.map { $0 > 0 ? String($0) : "" }
            let altName = item.remoteIds?.anilibriaAlias?
                .replacingOccurrences(of: "-", with: " ")
                .capitalized ?? item.title

            var card = ShikimoriAnime(
                id: item.animeId,
                name: altName,
                russian: item.title,
                image: ShikimoriImage(original: fullPoster, preview: fullPoster),
                kind: item.type?.shortname ?? item.type?.name,
                score: scoreStr,
                status: item.animeStatus?.title,
                episodes: nil,
                episodesAired: nil,
                airedOn: yearStr
            )
            card.yummyId = item.animeId
            card.descriptionText = item.description
            card.sourceProvider = .yummyanime
            return card
        }
        AppLogger.shared.info("YummyAnime '\(query)': \(items.count) карточек")
        return items
    }

    // поиск через aniliberty.top (работает без vpn)
    func searchAniLiberty(query: String) async -> [ShikimoriAnime] {
        var comps = URLComponents(string: "https://aniliberty.top/api/v1/app/search/releases")
        comps?.queryItems = [URLQueryItem(name: "query", value: query)]
        guard let url = comps?.url else { return [] }
        var req = URLRequest(url: url)
        req.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)", forHTTPHeaderField: "User-Agent")

        guard let (data, resp) = try? await session.data(for: req),
              let http = resp as? HTTPURLResponse, http.statusCode == 200,
              let decoded = try? JSONDecoder().decode([AniLibertyRelease].self, from: data) else {
            AppLogger.shared.warn("AniLiberty поиск '\(query)': нет ответа")
            return []
        }

        let items: [ShikimoriAnime] = decoded.prefix(10).map { rel in
            let posterPath = rel.poster?.src ?? rel.poster?.preview
            let posterURL = posterPath.map { p in
                p.hasPrefix("http") ? p : "https://aniliberty.top\(p)"
            }
            let scoreStr = rel.rating?.average.flatMap { $0 > 0 ? String(format: "%.1f", $0) : nil }
            let yearStr = rel.year.map { String($0) }
            let ruTitle = rel.name?.main ?? rel.name?.english ?? "Без названия"
            let enTitle = rel.name?.english ?? ruTitle

            var card = ShikimoriAnime(
                id: rel.id,
                name: enTitle,
                russian: ruTitle,
                image: ShikimoriImage(original: posterURL, preview: posterURL),
                kind: rel.type?.description ?? rel.type?.value,
                score: scoreStr,
                status: rel.isOngoing == true ? "онгоинг" : "вышел",
                episodes: rel.episodesTotal,
                episodesAired: nil,
                airedOn: yearStr
            )
            card.descriptionText = rel.description
            card.sourceProvider = .aniliberty
            return card
        }
        AppLogger.shared.info("AniLiberty '\(query)': \(items.count) карточек")
        return items
    }

    // запасной поиск через shikimori.io
    func searchShikimori(query: String) async -> [ShikimoriAnime] {
        var comps = URLComponents(string: "https://shikimori.io/api/animes")
        comps?.queryItems = [
            URLQueryItem(name: "search", value: query),
            URLQueryItem(name: "limit", value: "8")
        ]
        guard let url = comps?.url else { return [] }
        var req = URLRequest(url: url)
        req.setValue("AnimeStream/1.0", forHTTPHeaderField: "User-Agent")

        guard let (data, resp) = try? await session.data(for: req),
              let http = resp as? HTTPURLResponse, http.statusCode == 200,
              var items = try? JSONDecoder().decode([ShikimoriAnime].self, from: data) else {
            return []
        }
        for idx in items.indices {
            items[idx].sourceProvider = .shikimori
        }
        AppLogger.shared.info("Shikimori '\(query)': \(items.count) карточек")
        return items
    }

    // загрузка списка серий и плееров (kodik, alloha и др.) с yummyanime
    func fetchYummyVideos(animeId: Int) async -> [YummyVideoItem] {
        guard let url = URL(string: "https://api.yani.tv/anime/\(animeId)/videos") else { return [] }
        var req = URLRequest(url: url)
        req.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")
        req.setValue("application/json", forHTTPHeaderField: "Accept")

        guard let (data, resp) = try? await session.data(for: req),
              let http = resp as? HTTPURLResponse, http.statusCode == 200,
              let decoded = try? JSONDecoder().decode(YummyVideosResponse.self, from: data) else {
            AppLogger.shared.warn("YummyAnime видео id=\(animeId): не удалось загрузить")
            return []
        }

        let videos: [YummyVideoItem] = decoded.response.compactMap { v in
            guard var rawUrl = v.iframeUrl?.trimmingCharacters(in: .whitespacesAndNewlines), !rawUrl.isEmpty else {
                return nil
            }
            if rawUrl.hasPrefix("//") {
                rawUrl = "https:\(rawUrl)"
            }
            let playerName = (v.data?.player ?? "Плеер")
                .replacingOccurrences(of: "Плеер ", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let dubName = (v.data?.dubbing ?? "Оригинал")
                .replacingOccurrences(of: "Озвучка ", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return YummyVideoItem(
                id: v.videoId,
                player: playerName.isEmpty ? "Плеер" : playerName,
                dubbing: dubName.isEmpty ? "Озвучка" : dubName,
                episodeNumber: v.number ?? "1",
                iframeURL: rawUrl,
                duration: v.duration
            )
        }
        AppLogger.shared.info("YummyAnime видео id=\(animeId): загружено \(videos.count) потоков")
        return videos
    }

    // быстрый поиск anime_id на yummyanime по названию тайтла
    func findYummyAnimeId(for title: String) async -> (id: Int, title: String, posterURL: URL?)? {
        let results = await searchYummyAnime(query: title, limit: 3)
        guard let first = results.first, let yid = first.yummyId else { return nil }
        return (yid, first.displayTitle, first.originalURL)
    }

    // получение открытого профиля yummyanime по нику, id или ссылке
    func fetchYummyPublicProfile(identifier: String) async throws -> (id: Int, nickname: String, avatarURL: String?) {
        var cleaned = identifier.trimmingCharacters(in: .whitespacesAndNewlines)
        if let range = cleaned.range(of: "/users/") {
            cleaned = String(cleaned[range.upperBound...])
                .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        }
        guard !cleaned.isEmpty else {
            throw NSError(domain: "YummyAnime", code: 1, userInfo: [NSLocalizedDescriptionKey: "Введи ник или ID профиля"])
        }

        let pathSegment: String
        if cleaned.allSatisfy({ $0.isNumber }) {
            pathSegment = "id\(cleaned)"
        } else {
            pathSegment = cleaned.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? cleaned
        }

        guard let url = URL(string: "https://api.yani.tv/users/\(pathSegment)") else {
            throw NSError(domain: "YummyAnime", code: 2, userInfo: [NSLocalizedDescriptionKey: "Некорректный ID или ник"])
        }

        var req = URLRequest(url: url)
        req.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)", forHTTPHeaderField: "User-Agent")
        req.setValue("application/json", forHTTPHeaderField: "Accept")

        let (data, resp) = try await session.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200, let decoded = try? JSONDecoder().decode(YummyUserResponse.self, from: data) else {
            throw NSError(domain: "YummyAnime", code: code, userInfo: [NSLocalizedDescriptionKey: "Профиль «\(cleaned)» не найден (проверь ник или числовой ID)"])
        }
        let u = decoded.response
        let avatar = Self.normalizeYummyPoster(u.avatars?.big ?? u.avatars?.small)
        return (u.id, u.nickname ?? "id\(u.id)", avatar)
    }

    // вход в аккаунт yummyanime по логину и паролю
    func loginYummy(login: String, password: String) async throws -> String {
        guard let url = URL(string: "https://api.yani.tv/profile/login") else {
            throw NSError(domain: "YummyAnime", code: 1, userInfo: [NSLocalizedDescriptionKey: "Ошибка адреса"])
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)", forHTTPHeaderField: "User-Agent")
        let body: [String: Any] = ["login": login, "password": password]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, resp) = try await session.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let r = json["response"] as? [String: Any], let token = r["token"] as? String, !token.isEmpty {
                return token
            }
            if let errMsg = json["error"] as? String, !errMsg.isEmpty {
                throw NSError(domain: "YummyAnime", code: code, userInfo: [NSLocalizedDescriptionKey: errMsg])
            }
        }
        throw NSError(domain: "YummyAnime", code: code, userInfo: [NSLocalizedDescriptionKey: "Не удалось войти (HTTP \(code)). Попробуй вход по токену."])
    }

    // получение своего профиля по bearer токену
    func fetchYummyMyProfile(token: String) async throws -> (id: Int, nickname: String, avatarURL: String?) {
        guard let url = URL(string: "https://api.yani.tv/profile") else {
            throw NSError(domain: "YummyAnime", code: 1, userInfo: [NSLocalizedDescriptionKey: "Ошибка адреса"])
        }
        var req = URLRequest(url: url)
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)", forHTTPHeaderField: "User-Agent")

        let (data, resp) = try await session.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200, let decoded = try? JSONDecoder().decode(YummyUserResponse.self, from: data) else {
            throw NSError(domain: "YummyAnime", code: code, userInfo: [NSLocalizedDescriptionKey: "Токен недействителен или истек (HTTP \(code))"])
        }
        let u = decoded.response
        let avatar = Self.normalizeYummyPoster(u.avatars?.big ?? u.avatars?.small)
        return (u.id, u.nickname ?? "id\(u.id)", avatar)
    }

    // загрузка списков аниме пользователя (публичных или по токену)
    func fetchYummyLists(userId: Int?, token: String?) async throws -> [YummyLibraryEntry] {
        let urlStr: String
        if let token, !token.isEmpty {
            urlStr = "https://api.yani.tv/profile/lists"
        } else if let userId {
            urlStr = "https://api.yani.tv/users/\(userId)/lists"
        } else {
            return []
        }

        guard let url = URL(string: urlStr) else { return [] }
        var req = URLRequest(url: url)
        if let token, !token.isEmpty {
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)", forHTTPHeaderField: "User-Agent")

        let (data, resp) = try await session.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200, let decoded = try? JSONDecoder().decode(YummyListsResponse.self, from: data) else {
            throw NSError(domain: "YummyAnime", code: code, userInfo: [NSLocalizedDescriptionKey: "Не удалось загрузить списки (HTTP \(code))"])
        }

        return decoded.response.compactMap { item in
            let listId = item.user?.list?.list?.id
            let status: WatchStatus
            switch listId {
            case 0: status = .watching
            case 1: status = .planned
            case 2: status = .completed
            case 3, 5: status = .onHold
            default: status = .planned
            }
            let poster = Self.normalizeYummyPoster(item.poster?.fullsize ?? item.poster?.big ?? item.poster?.medium)
            let updated = item.date.map { Date(timeIntervalSince1970: TimeInterval($0)) } ?? Date()
            let score = (item.rating ?? 0) > 0 ? item.rating : nil
            return YummyLibraryEntry(
                id: item.animeId,
                title: item.title,
                originalTitle: item.animeUrl?.replacingOccurrences(of: "-", with: " ").capitalized ?? item.title,
                posterURL: poster,
                score: score,
                year: item.year.map { $0 > 0 ? String($0) : "" },
                status: status,
                watchedEpisodes: 0,
                totalEpisodes: nil,
                updatedAt: updated
            )
        }
    }

    // отправка изменения статуса обратно на yummyanime (при входе по токену)
    func pushYummyStatus(animeId: Int, status: WatchStatus, token: String) async {
        guard let url = URL(string: "https://api.yani.tv/anime/\(animeId)/list") else { return }
        let listId: Int
        switch status {
        case .watching: listId = 0
        case .planned: listId = 1
        case .completed: listId = 2
        case .onHold: listId = 5
        }
        var req = URLRequest(url: url)
        req.httpMethod = "PUT"
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)", forHTTPHeaderField: "User-Agent")
        req.httpBody = try? JSONSerialization.data(withJSONObject: ["list_id": listId])
        if let (_, resp) = try? await session.data(for: req) {
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            AppLogger.shared.info("YummyAnime синк статуса anime=\(animeId) list=\(listId): HTTP \(code)")
        }
    }

    private static func normalizeYummyPoster(_ raw: String?) -> String? {
        guard let raw, !raw.isEmpty else { return nil }
        if raw.hasPrefix("http://") || raw.hasPrefix("https://") { return raw }
        if raw.hasPrefix("//") { return "https:\(raw)" }
        return "https://static.yani.tv\(raw)"
    }
}

// модели ответа api.yani.tv
private struct YummySearchResponse: Decodable {
    let response: [YummyAnimeDTO]
}

private struct YummyAnimeDTO: Decodable {
    let animeId: Int
    let title: String
    let description: String?
    let year: Int?
    let poster: YummyPosterDTO?
    let rating: YummyRatingDTO?
    let type: YummyTypeDTO?
    let animeStatus: YummyStatusDTO?
    let remoteIds: YummyRemoteIdsDTO?

    enum CodingKeys: String, CodingKey {
        case animeId = "anime_id"
        case title, description, year, poster, rating, type
        case animeStatus = "anime_status"
        case remoteIds = "remote_ids"
    }
}

private struct YummyPosterDTO: Decodable {
    let fullsize: String?
    let big: String?
    let medium: String?
    let small: String?
}

private struct YummyRatingDTO: Decodable {
    let average: Double?
    let shikimoriRating: Double?

    enum CodingKeys: String, CodingKey {
        case average
        case shikimoriRating = "shikimori_rating"
    }
}

private struct YummyTypeDTO: Decodable {
    let name: String?
    let shortname: String?
}

private struct YummyStatusDTO: Decodable {
    let title: String?
}

private struct YummyRemoteIdsDTO: Decodable {
    let anilibriaAlias: String?

    enum CodingKeys: String, CodingKey {
        case anilibriaAlias = "anilibria_alias"
    }
}

private struct YummyVideosResponse: Decodable {
    let response: [YummyVideoDTO]
}

private struct YummyVideoDTO: Decodable {
    let videoId: Int
    let number: String?
    let iframeUrl: String?
    let duration: Int?
    let data: YummyVideoDataDTO?

    enum CodingKeys: String, CodingKey {
        case videoId = "video_id"
        case number, duration, data
        case iframeUrl = "iframe_url"
    }
}

private struct YummyVideoDataDTO: Decodable {
    let player: String?
    let dubbing: String?
}

private struct YummyUserResponse: Decodable {
    let response: YummyUserDTO
}

private struct YummyUserDTO: Decodable {
    let id: Int
    let nickname: String?
    let avatars: YummyAvatarsDTO?
}

private struct YummyAvatarsDTO: Decodable {
    let small: String?
    let big: String?
    let full: String?
}

private struct YummyListsResponse: Decodable {
    let response: [YummyListItemDTO]
}

private struct YummyListItemDTO: Decodable {
    let animeId: Int
    let animeUrl: String?
    let title: String
    let date: Int?
    let year: Int?
    let rating: Double?
    let poster: YummyPosterDTO?
    let user: YummyListUserDTO?

    enum CodingKeys: String, CodingKey {
        case animeId = "anime_id"
        case animeUrl = "anime_url"
        case title, date, year, rating, poster, user
    }
}

private struct YummyListUserDTO: Decodable {
    let list: YummyListOuterDTO?
}

private struct YummyListOuterDTO: Decodable {
    let list: YummyListInnerDTO?
}

private struct YummyListInnerDTO: Decodable {
    let id: Int?
    let href: String?
    let title: String?
}

// модели ответа aniliberty.top
private struct AniLibertyRelease: Decodable {
    let id: Int
    let year: Int?
    let description: String?
    let isOngoing: Bool?
    let episodesTotal: Int?
    let name: AniLibertyName?
    let type: AniLibertyType?
    let poster: AniLibertyPoster?
    let rating: AniLibertyRating?

    enum CodingKeys: String, CodingKey {
        case id, year, description, name, type, poster, rating
        case isOngoing = "is_ongoing"
        case episodesTotal = "episodes_total"
    }
}

private struct AniLibertyName: Decodable {
    let main: String?
    let english: String?
}

private struct AniLibertyType: Decodable {
    let value: String?
    let description: String?
}

private struct AniLibertyPoster: Decodable {
    let src: String?
    let preview: String?
}

private struct AniLibertyRating: Decodable {
    let average: Double?
}
