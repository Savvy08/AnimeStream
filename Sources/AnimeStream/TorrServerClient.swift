import Darwin
import Foundation

// клиент http api torrserver и внешнего поиска
final class TorrServerClient: @unchecked Sendable {
    let baseURL: URL
    private let session: URLSession
    private let fastSession: URLSession
    private let preloadSession: URLSession
    private let probeLock = NSLock()
    private var activeProbes: [Process] = []

    init(port: Int = 18095) {
        self.baseURL = URL(string: "http://127.0.0.1:\(port)")!
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 25
        cfg.timeoutIntervalForResource = 45
        self.session = URLSession(configuration: cfg)

        let fastCfg = URLSessionConfiguration.default
        fastCfg.timeoutIntervalForRequest = 6.0
        fastCfg.timeoutIntervalForResource = 9.0
        self.fastSession = URLSession(configuration: fastCfg)

        let preCfg = URLSessionConfiguration.default
        preCfg.timeoutIntervalForRequest = 8.0
        preCfg.timeoutIntervalForResource = 10.0
        self.preloadSession = URLSession(configuration: preCfg)
    }

    // освобождение сетевых сессий при выходе из приложения
    func shutdownSessions() {
        session.invalidateAndCancel()
        fastSession.invalidateAndCancel()
        preloadSession.invalidateAndCancel()
    }

    // добавление рабочих http и udp трекеров к magnet-ссылке
    private func enrichMagnet(_ raw: String) -> String {
        guard raw.lowercased().hasPrefix("magnet:?") else { return raw }
        let defaultTrackers = [
            "http://tr.rutor.org:2710/announce",
            "http://tracker.opentrackr.org:1337/announce",
            "http://bt01.nnm-club.info:2710/announce",
            "http://bt02.nnm-club.info:2710/announce",
            "http://bt4.t-ru.org/ann?magnet",
            "http://t.nyaatracker.com/announce",
            "udp://tracker.opentrackr.org:1337/announce",
            "udp://opentor.org:2710",
            "udp://open.stealth.si:80/announce"
        ]
        var result = raw
        for tr in defaultTrackers {
            let encoded = tr.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? tr
            if !result.contains(encoded) && !result.contains(tr) {
                result += "&tr=\(encoded)"
            }
        }
        return result
    }

    // проверка доступности сервера
    func echo() async -> String? {
        let url = baseURL.appendingPathComponent("echo")
        guard let (data, resp) = try? await session.data(from: url),
              let http = resp as? HTTPURLResponse, http.statusCode == 200 else {
            return nil
        }
        return String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // ожидание старта сервера
    func waitUntilReady(timeoutSeconds: Double = 10) async -> String? {
        let deadline = Date().addingTimeInterval(timeoutSeconds)
        while Date() < deadline {
            if let ver = await echo(), !ver.isEmpty {
                return ver
            }
            try? await Task.sleep(nanoseconds: 250_000_000)
        }
        return nil
    }

    // настройка буфера (ram или диск), скорости канала и профиля охлаждения без rutor-индексатора
    func configureRamCache(
        cacheSizeMB: Int,
        performanceMode: PerformanceMode = .balanced,
        useDiskCache: Bool = false,
        diskCachePath: String = "",
        downloadRateLimitMB: Int? = nil
    ) async throws {
        let url = baseURL.appendingPathComponent("settings")
        var getReq = URLRequest(url: url)
        getReq.httpMethod = "POST"
        getReq.setValue("application/json", forHTTPHeaderField: "Content-Type")
        getReq.httpBody = #"{"action":"get"}"#.data(using: .utf8)

        let (data, _) = try await session.data(for: getReq)
        guard var sets = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return
        }

        sets["CacheSize"] = cacheSizeMB * 1024 * 1024
        sets["UseDisk"] = useDiskCache
        sets["TorrentsSavePath"] = useDiskCache ? diskCachePath : ""
        sets["RemoveCacheOnDrop"] = true
        sets["ResponsiveMode"] = true
        sets["EnableRutorSearch"] = false
        sets["EnableTorznabSearch"] = false
        sets["EnableDLNA"] = false
        sets["EnableDebug"] = false
        sets["EnableIPv6"] = false
        sets["EnableLPD"] = false
        sets["EnableBonjour"] = false

        let resolvedRateMB = downloadRateLimitMB ?? DownloadRatePolicy.presetLimitMB(for: performanceMode)
        let rateLimitKB = resolvedRateMB <= 0 ? 0 : (resolvedRateMB * 1024)

        switch performanceMode {
        case .eco:
            sets["PreloadCache"] = 15
            sets["ReaderReadAHead"] = 60
            sets["ConnectionsLimit"] = 8
            sets["DownloadRateLimit"] = rateLimitKB
            sets["DisableUpload"] = true
            sets["DisableUTP"] = true
            sets["DisableUPNP"] = true
            sets["TorrentDisconnectTimeout"] = 15
        case .balanced:
            sets["PreloadCache"] = 25
            sets["ReaderReadAHead"] = 75
            sets["ConnectionsLimit"] = 14
            sets["DownloadRateLimit"] = rateLimitKB
            sets["DisableUpload"] = true
            sets["DisableUTP"] = true
            sets["DisableUPNP"] = true
            sets["TorrentDisconnectTimeout"] = 20
        case .full:
            sets["PreloadCache"] = 50
            sets["ReaderReadAHead"] = 95
            sets["ConnectionsLimit"] = 25
            sets["DownloadRateLimit"] = rateLimitKB
            sets["DisableUpload"] = false
            sets["DisableUTP"] = false
            sets["DisableUPNP"] = false
            sets["TorrentDisconnectTimeout"] = 30
        }

        let payload: [String: Any] = ["action": "set", "sets": sets]
        var setReq = URLRequest(url: url)
        setReq.httpMethod = "POST"
        setReq.setValue("application/json", forHTTPHeaderField: "Content-Type")
        setReq.httpBody = try JSONSerialization.data(withJSONObject: payload)
        _ = try await session.data(for: setReq)
    }

    // список сохраненных раздач
    func listTorrents() async throws -> [TorrentItem] {
        let data = try await postJSON(path: "torrents", body: ["action": "list"])
        return try JSONDecoder().decode([TorrentItem].self, from: data)
    }

    // добавление по magnet или url
    func addTorrent(link: String, title: String = "") async throws -> TorrentItem {
        let preparedLink = enrichMagnet(link)
        let payload: [String: Any] = [
            "action": "add",
            "link": preparedLink,
            "title": title,
            "save_to_db": true
        ]
        let data = try await postJSON(path: "torrents", body: payload)
        return try JSONDecoder().decode(TorrentItem.self, from: data)
    }

    // загрузка локального .torrent файла
    func uploadTorrentFile(fileURL: URL) async throws -> TorrentItem {
        let fileData = try Data(contentsOf: fileURL)
        let boundary = "Boundary-\(UUID().uuidString)"
        let url = baseURL.appendingPathComponent("torrent/upload")

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")

        var body = Data()
        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append("Content-Disposition: form-data; name=\"save\"\r\n\r\ntrue\r\n".data(using: .utf8)!)
        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append("Content-Disposition: form-data; name=\"file\"; filename=\"\(fileURL.lastPathComponent)\"\r\n".data(using: .utf8)!)
        body.append("Content-Type: application/x-bittorrent\r\n\r\n".data(using: .utf8)!)
        body.append(fileData)
        body.append("\r\n--\(boundary)--\r\n".data(using: .utf8)!)
        req.httpBody = body

        let (data, resp) = try await session.data(for: req)
        if let http = resp as? HTTPURLResponse, http.statusCode >= 400 {
            throw NSError(domain: "TorrServer", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: "Ошибка загрузки .torrent (\(http.statusCode))"])
        }
        return try JSONDecoder().decode(TorrentItem.self, from: data)
    }

    // детали и статистика пиров
    func getTorrent(hash: String) async throws -> TorrentItem {
        let data = try await postJSON(path: "torrents", body: ["action": "get", "hash": hash])
        return try JSONDecoder().decode(TorrentItem.self, from: data)
    }

    // активный запрос метаданных через /stream?stat (будит торрент в torrserver)
    func fetchStreamStat(hash: String) async -> TorrentItem? {
        var comps = URLComponents(url: baseURL.appendingPathComponent("stream"), resolvingAgainstBaseURL: false)
        comps?.queryItems = [
            URLQueryItem(name: "link", value: hash),
            URLQueryItem(name: "stat", value: nil)
        ]
        guard let url = comps?.url,
              let (data, resp) = try? await fastSession.data(from: url),
              let http = resp as? HTTPURLResponse, http.statusCode == 200,
              let item = try? JSONDecoder().decode(TorrentItem.self, from: data) else {
            return nil
        }
        return item
    }

    // удаление раздачи из библиотеки
    func removeTorrent(hash: String) async throws {
        _ = try await postJSON(path: "torrents", body: ["action": "rem", "hash": hash])
    }

    // сброс активного кэша в памяти
    func dropTorrent(hash: String) async throws {
        _ = try await postJSON(path: "torrents", body: ["action": "drop", "hash": hash])
    }

    // чистая прямая ссылка на поток серии без двойного кодирования
    func streamURL(hash: String, file: TorrentFileStat) -> URL? {
        baseURL.appendingPathComponent("play/\(hash)/\(file.id)")
    }

    // прогрев буфера перед запуском плеера с логированием
    func preload(hash: String, fileId: Int) async {
        var comps = URLComponents(url: baseURL.appendingPathComponent("stream"), resolvingAgainstBaseURL: false)
        comps?.queryItems = [
            URLQueryItem(name: "link", value: hash),
            URLQueryItem(name: "index", value: String(fileId)),
            URLQueryItem(name: "preload", value: nil)
        ]
        guard let url = comps?.url else { return }
        AppLogger.shared.info("Preload старт: hash=\(hash.prefix(8)) fileId=\(fileId)")
        do {
            let (_, resp) = try await preloadSession.data(from: url)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            AppLogger.shared.info("Preload ответ: HTTP \(code)")
        } catch {
            AppLogger.shared.warn("Preload таймаут/ошибка: \(error.localizedDescription)")
        }
    }

    // поиск через встроенный rutor torrserver
    func searchRutor(query: String) async -> [SearchResult] {
        var comps = URLComponents(url: baseURL.appendingPathComponent("search/"), resolvingAgainstBaseURL: false)
        comps?.queryItems = [URLQueryItem(name: "query", value: query)]
        guard let url = comps?.url,
              let (data, resp) = try? await fastSession.data(from: url),
              let http = resp as? HTTPURLResponse, http.statusCode == 200,
              let items = try? JSONDecoder().decode([TorrServerSearchItem].self, from: data) else {
            return []
        }
        return items.compactMap { item in
            guard let magnet = item.magnet, !magnet.isEmpty else { return nil }
            let title = (item.title?.isEmpty == false ? item.title : item.name) ?? "Без названия"
            return SearchResult(
                title: title,
                magnet: magnet,
                size: item.size ?? "",
                seeders: item.seed ?? 0,
                peers: item.peer ?? 0,
                source: item.tracker ?? "Rutor"
            )
        }
    }

    // поиск по nnm-club (сначала tracker.php, затем portal.php) с cp1251 кодировкой
    func searchNNMClub(query: String) async -> [SearchResult] {
        let cp1251 = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.windowsCyrillic.rawValue)))
        let encodedQuery = encodeCP1251(query, encoding: cp1251)

        let searchURLs = [
            "https://nnmclub.to/forum/tracker.php?nm=\(encodedQuery)",
            "https://nnmclub.to/forum/portal.php?q=\(encodedQuery)"
        ]

        var html = ""
        for urlStr in searchURLs {
            guard let url = URL(string: urlStr) else { continue }
            var req = URLRequest(url: url)
            req.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)", forHTTPHeaderField: "User-Agent")
            if let (data, resp) = try? await fastSession.data(for: req),
               let http = resp as? HTTPURLResponse, http.statusCode == 200 {
                let page = String(data: data, encoding: cp1251) ?? String(data: data, encoding: .utf8) ?? ""
                if page.contains("viewtopic.php?t=") {
                    html = page
                    break
                }
            }
        }
        guard !html.isEmpty else {
            AppLogger.shared.info("NNM-Club '\(query)': 0 (нет ответа или пусто)")
            return []
        }

        let pattern = #"href="(viewtopic\.php\?t=\d+)"[^>]*>(.*?)</a>"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]) else {
            return []
        }
        let matches = regex.matches(in: html, range: NSRange(html.startIndex..., in: html))
        let queryWords = query
            .lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { $0.count >= 3 }

        var candidates: [(String, String)] = []
        var seen = Set<String>()
        for m in matches {
            guard m.numberOfRanges > 2,
                  let rHref = Range(m.range(at: 1), in: html),
                  let rTitle = Range(m.range(at: 2), in: html) else { continue }
            let href = String(html[rHref])
            if seen.contains(href) { continue }
            let cleanTitle = String(html[rTitle])
                .replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard cleanTitle.count > 10 else { continue }
            let lower = cleanTitle.lowercased()
            if queryWords.isEmpty || queryWords.contains(where: { lower.contains($0) }) {
                seen.insert(href)
                candidates.append((href, cleanTitle))
                if candidates.count >= 8 { break }
            }
        }

        let results: [SearchResult] = await withTaskGroup(of: SearchResult?.self) { group in
            for (href, title) in candidates {
                group.addTask { [weak self] in
                    guard let self, let topicURL = URL(string: "https://nnmclub.to/forum/\(href)") else { return nil }
                    var tReq = URLRequest(url: topicURL)
                    tReq.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)", forHTTPHeaderField: "User-Agent")
                    guard let (tData, _) = try? await self.fastSession.data(for: tReq) else { return nil }
                    let tHtml = String(data: tData, encoding: cp1251) ?? String(data: tData, encoding: .utf8) ?? ""
                    guard let magRegex = try? NSRegularExpression(pattern: #"magnet:\?xt=urn:btih:[a-zA-Z0-9]+"#),
                          let magMatch = magRegex.firstMatch(in: tHtml, range: NSRange(tHtml.startIndex..., in: tHtml)),
                          let rMag = Range(magMatch.range, in: tHtml) else {
                        return nil
                    }
                    return SearchResult(
                        title: title,
                        magnet: String(tHtml[rMag]),
                        size: "",
                        seeders: 10,
                        peers: 10,
                        source: "NNM-Club"
                    )
                }
            }
            var out: [SearchResult] = []
            for await item in group {
                if let item { out.append(item) }
            }
            return out
        }
        AppLogger.shared.info("NNM-Club '\(query)': \(results.count) раздач")
        return results
    }

    // поиск по nyaa.si rss (хорошо находит аниме по оригинальному/английскому названию)
    func searchNyaa(query: String) async -> [SearchResult] {
        var comps = URLComponents(string: "https://nyaa.si/")
        comps?.queryItems = [
            URLQueryItem(name: "page", value: "rss"),
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "c", value: "1_0")
        ]
        guard let url = comps?.url else { return [] }
        var req = URLRequest(url: url)
        req.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)", forHTTPHeaderField: "User-Agent")
        guard let (data, resp) = try? await fastSession.data(for: req),
              let http = resp as? HTTPURLResponse, http.statusCode == 200,
              let xml = String(data: data, encoding: .utf8) else {
            return []
        }

        let itemPattern = #"<item>(.*?)</item>"#
        guard let itemRegex = try? NSRegularExpression(pattern: itemPattern, options: [.dotMatchesLineSeparators]) else {
            return []
        }
        let matches = itemRegex.matches(in: xml, range: NSRange(xml.startIndex..., in: xml))
        var out: [SearchResult] = []

        func extractTag(_ tag: String, from block: String) -> String? {
            let p = "<\(tag)>(.*?)</\(tag)>"
            guard let r = try? NSRegularExpression(pattern: p, options: [.dotMatchesLineSeparators]),
                  let m = r.firstMatch(in: block, range: NSRange(block.startIndex..., in: block)),
                  m.numberOfRanges > 1,
                  let range = Range(m.range(at: 1), in: block) else { return nil }
            return String(block[range])
                .replacingOccurrences(of: "<![CDATA[", with: "")
                .replacingOccurrences(of: "]]>", with: "")
                .replacingOccurrences(of: "&amp;", with: "&")
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }

        for m in matches.prefix(10) {
            guard m.numberOfRanges > 1, let r = Range(m.range(at: 1), in: xml) else { continue }
            let block = String(xml[r])
            guard let title = extractTag("title", from: block),
                  let hash = extractTag("nyaa:infoHash", from: block), !hash.isEmpty else { continue }
            let size = extractTag("nyaa:size", from: block) ?? ""
            let seeders = Int(extractTag("nyaa:seeders", from: block) ?? "0") ?? 0
            let peers = Int(extractTag("nyaa:leechers", from: block) ?? "0") ?? 0
            let magnet = "magnet:?xt=urn:btih:\(hash)"
            out.append(SearchResult(
                title: title,
                magnet: magnet,
                size: size,
                seeders: seeders,
                peers: peers,
                source: "Nyaa"
            ))
        }
        AppLogger.shared.info("Nyaa '\(query)': \(out.count) раздач")
        return out
    }

    private func encodeCP1251(_ text: String, encoding: String.Encoding) -> String {
        guard let data = text.data(using: encoding) else {
            return text.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? text
        }
        var out = ""
        for byte in data {
            if (byte >= 48 && byte <= 57) || (byte >= 65 && byte <= 90) || (byte >= 97 && byte <= 122) || byte == 45 || byte == 95 || byte == 46 {
                out.append(Character(UnicodeScalar(byte)))
            } else if byte == 32 {
                out.append("+")
            } else {
                out += String(format: "%%%02X", byte)
            }
        }
        return out
    }

    // завершение всех запущенных процессов ffprobe при выходе
    func cancelAllProbes() {
        probeLock.lock()
        let procs = activeProbes
        activeProbes.removeAll()
        probeLock.unlock()

        for proc in procs where proc.isRunning {
            let pid = proc.processIdentifier
            proc.terminate()
            usleep(100_000)
            if proc.isRunning {
                kill(pid, SIGKILL)
            }
        }
    }

    // измерение длительности файла через локальный ffprobe (кэшируется один раз)
    func probeDurationSeconds(hash: String, fileId: Int) async -> Double? {
        let paths = ["/opt/homebrew/bin/ffprobe", "/usr/local/bin/ffprobe"]
        guard let ffprobePath = paths.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else {
            return nil
        }
        let url = baseURL.appendingPathComponent("play/\(hash)/\(fileId)").absoluteString
        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async { [weak self] in
                let proc = Process()
                proc.executableURL = URL(fileURLWithPath: ffprobePath)
                proc.arguments = [
                    "-v", "quiet",
                    "-show_entries", "format=duration",
                    "-of", "default=noprint_wrappers=1:nokey=1",
                    url
                ]
                let pipe = Pipe()
                proc.standardOutput = pipe
                proc.standardError = FileHandle.nullDevice
                do {
                    try proc.run()
                    self?.probeLock.lock()
                    self?.activeProbes.append(proc)
                    self?.probeLock.unlock()

                    let timer = DispatchWorkItem { if proc.isRunning { proc.terminate() } }
                    DispatchQueue.global().asyncAfter(deadline: .now() + 14, execute: timer)
                    proc.waitUntilExit()
                    timer.cancel()

                    self?.probeLock.lock()
                    self?.activeProbes.removeAll { $0 === proc }
                    self?.probeLock.unlock()

                    let data = pipe.fileHandleForReading.readDataToEndOfFile()
                    let str = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                    continuation.resume(returning: Double(str))
                } catch {
                    continuation.resume(returning: nil)
                }
            }
        }
    }

    // поиск через внешний jacred (быстрый таймаут)
    func searchJacRed(baseURLString: String, query: String) async -> [SearchResult] {
        let trimmed = baseURLString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let base = URL(string: trimmed) else { return [] }
        var comps = URLComponents(url: base.appendingPathComponent("api/v1.0/torrents"), resolvingAgainstBaseURL: false)
        comps?.queryItems = [URLQueryItem(name: "search", value: query)]
        guard let url = comps?.url,
              let (data, resp) = try? await fastSession.data(from: url),
              let http = resp as? HTTPURLResponse, http.statusCode == 200,
              let items = try? JSONDecoder().decode([JacRedItem].self, from: data) else {
            return []
        }
        return items.compactMap { item in
            guard let magnet = item.magnet, !magnet.isEmpty else { return nil }
            return SearchResult(
                title: item.title ?? "Без названия",
                magnet: magnet,
                size: item.sizeName ?? "",
                seeders: item.sid ?? 0,
                peers: item.pir ?? 0,
                source: item.tracker ?? "JacRed"
            )
        }
    }

    // поиск карточек аниме через shikimori.io
    func searchAnimeCards(query: String) async -> [ShikimoriAnime] {
        var comps = URLComponents(string: "https://shikimori.io/api/animes")
        comps?.queryItems = [
            URLQueryItem(name: "search", value: query),
            URLQueryItem(name: "limit", value: "8")
        ]
        guard let url = comps?.url else { return [] }
        var req = URLRequest(url: url)
        req.setValue("AnimeStream/1.0", forHTTPHeaderField: "User-Agent")
        guard let (data, resp) = try? await fastSession.data(for: req),
              let http = resp as? HTTPURLResponse, http.statusCode == 200,
              let items = try? JSONDecoder().decode([ShikimoriAnime].self, from: data) else {
            return []
        }
        return items
    }

    private func postJSON(path: String, body: [String: Any]) async throws -> Data {
        let url = baseURL.appendingPathComponent(path)
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, resp) = try await session.data(for: req)
        if let http = resp as? HTTPURLResponse, http.statusCode >= 400 {
            throw NSError(domain: "TorrServer", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: "HTTP \(http.statusCode)"])
        }
        return data
    }
}
