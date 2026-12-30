import Foundation

// пространство в боковой панели (как в arc)
enum AppWorkspace: String, Codable, CaseIterable, Identifiable {
    case yummyanime
    case torrents

    var id: String { rawValue }

    var title: String {
        switch self {
        case .yummyanime: return "YummyAnime"
        case .torrents: return "Торренты"
        }
    }
}

// порядок сортировки списков в библиотеке
enum LibrarySortOrder: String, Codable, CaseIterable, Identifiable {
    case updatedAt
    case title
    case rating
    case progress

    var id: String { rawValue }

    var title: String {
        switch self {
        case .updatedAt: return "По обновлению"
        case .title: return "По названию"
        case .rating: return "По рейтингу"
        case .progress: return "По прогрессу"
        }
    }
}

// режим подключения профиля yummyanime
enum YummyAuthMode: String, Codable, Equatable {
    case none
    case publicProfile
    case token
}

// сохраненный профиль yummyanime
struct YummyProfile: Codable, Equatable {
    var mode: YummyAuthMode = .none
    var userId: Int? = nil
    var nickname: String = ""
    var avatarURL: String? = nil
    var accessToken: String? = nil
    var lastSyncAt: Date? = nil

    var isConnected: Bool {
        mode != .none && (!nickname.isEmpty || userId != nil)
    }
}

// запись тайтла в пространстве yummyanime
struct YummyLibraryEntry: Codable, Identifiable, Hashable {
    let id: Int
    var title: String
    var originalTitle: String
    var posterURL: String?
    var score: Double?
    var year: String?
    var status: WatchStatus
    var watchedEpisodes: Int = 0
    var totalEpisodes: Int? = nil
    var updatedAt: Date = Date()
}

// источник обложек и карточек аниме
enum MetadataProvider: String, Codable, CaseIterable, Identifiable {
    case yummyanime
    case aniliberty
    case shikimori

    var id: String { rawValue }

    var title: String {
        switch self {
        case .yummyanime: return "YummyAnime"
        case .aniliberty: return "AniLiberty"
        case .shikimori: return "Shikimori"
        }
    }

    var subtitle: String {
        switch self {
        case .yummyanime: return "Каталог обложек, поиск и онлайн-плеер"
        case .aniliberty: return "Каталог и обложки релизов AniLibria"
        case .shikimori: return "Запасной каталог обложек"
        }
    }
}

// видеоплеер серии из yummyanime
struct YummyVideoItem: Identifiable, Hashable {
    let id: Int
    let player: String
    let dubbing: String
    let episodeNumber: String
    let iframeURL: String
    let duration: Int?

    var episodeSortKey: Double {
        Double(episodeNumber.replacingOccurrences(of: ",", with: ".")) ?? 99999
    }
}

// тема оформления приложения
enum AppThemeMode: String, Codable, CaseIterable, Identifiable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: return "Авто (система)"
        case .light: return "Светлая"
        case .dark: return "Темная"
        }
    }
}

// вкладки настроек внутри окна
enum SettingsTab: String, CaseIterable, Identifiable {
    case appearance
    case system
    case data
    case logs

    var id: String { rawValue }

    var title: String {
        switch self {
        case .appearance: return "Оформление"
        case .system: return "Система"
        case .data: return "Данные"
        case .logs: return "Логи"
        }
    }

    var systemImage: String {
        switch self {
        case .appearance: return "paintbrush"
        case .system: return "gearshape"
        case .data: return "externaldrive"
        case .logs: return "doc.text.magnifyingglass"
        }
    }
}

// статус просмотра
enum WatchStatus: String, Codable, CaseIterable, Identifiable {
    case watching
    case completed
    case planned
    case onHold

    var id: String { rawValue }

    var title: String {
        switch self {
        case .watching: return "Смотрю"
        case .completed: return "Просмотрено"
        case .planned: return "Планы"
        case .onHold: return "Отложено"
        }
    }

    var systemImage: String {
        switch self {
        case .watching: return "play.circle"
        case .completed: return "checkmark.circle"
        case .planned: return "bookmark"
        case .onHold: return "pause.circle"
        }
    }
}

// вкладки библиотеки в боковой панели
enum LibraryTab: String, CaseIterable, Identifiable {
    case watching
    case completed
    case planned
    case onHold
    case all

    var id: String { rawValue }

    var title: String {
        switch self {
        case .watching: return "Смотрю"
        case .completed: return "Просмотрено"
        case .planned: return "Планы"
        case .onHold: return "Отложено"
        case .all: return "Все"
        }
    }
}

// режим производительности и охлаждения
enum PerformanceMode: String, Codable, CaseIterable, Identifiable {
    case eco
    case balanced
    case full

    var id: String { rawValue }

    var title: String {
        switch self {
        case .eco: return "Минимум"
        case .balanced: return "Стандарт"
        case .full: return "Максимум"
        }
    }

    var subtitle: String {
        switch self {
        case .eco:
            return "Минимальный нагрев: E-ядра, 8 соединений, лимит 8 МБ/с, без раздачи и uTP, легкий рендер IINA."
        case .balanced:
            return "Баланс температуры и скорости: 14 соединений, лимит 16 МБ/с, без раздачи и uTP, аппаратное декодирование."
        case .full:
            return "Полная скорость: 25 соединений, без лимита скорости, стандартный рендер IINA."
        }
    }

    var isLowPower: Bool {
        self != .full
    }

    var ipcPollIntervalSeconds: UInt64 {
        switch self {
        case .eco: return 12
        case .balanced: return 8
        case .full: return 6
        }
    }
}

// расчет системных и стандартных ядер cpu
enum CpuCorePolicy {
    static var totalCores: Int {
        max(1, ProcessInfo.processInfo.processorCount)
    }

    static var minPresetCores: Int {
        1
    }

    static var standardCores: Int {
        switch totalCores {
        case ...2: return 1
        case 3...6: return 2
        case 7...8: return 3
        case 9...12: return 4
        default: return min(6, max(4, totalCores / 2))
        }
    }

    static var maxPresetCores: Int {
        switch totalCores {
        case ...2: return totalCores
        case 3...4: return totalCores
        case 5...6: return totalCores - 1
        case 7...8: return 6
        case 9...12: return totalCores - 2
        default: return min(totalCores, max(6, (totalCores * 3) / 4))
        }
    }

    static func presetCores(for mode: PerformanceMode) -> Int {
        switch mode {
        case .eco: return minPresetCores
        case .balanced: return standardCores
        case .full: return maxPresetCores
        }
    }

    // подбор профиля охлаждения при ручном выборе ядер ползунком
    static func effectiveMode(for cores: Int) -> PerformanceMode {
        let c = clamped(cores)
        if c <= max(1, standardCores - 1) { return .eco }
        if c <= min(totalCores, standardCores + 1) { return .balanced }
        return .full
    }

    static func clamped(_ value: Int) -> Int {
        min(totalCores, max(1, value))
    }

    static func tierDescriptions() -> (low: String, mid: String, high: String) {
        let total = totalCores
        if total <= 2 {
            return (
                low: "1 ядро - минимальный нагрев, хватает для 1080p и аппаратного 4K.",
                mid: "1 ядро - баланс температуры и скорости для этой системы.",
                high: "\(total) ядра - максимум скорости, но выше нагрев."
            )
        }
        let lowHi = max(1, min(2, standardCores - 1))
        let midLo = max(lowHi + 1, standardCores)
        let midHi = min(total, max(midLo, standardCores + 1))
        let highLo = min(total, midHi + 1)

        let lowLabel = lowHi == 1 ? "1 ядро" : "1-\(lowHi) ядра"
        let midLabel = midLo == midHi ? "\(midLo) ядра" : "\(midLo)-\(midHi) ядра"
        let highLabel = highLo == total ? "\(total) ядер" : "\(highLo)-\(total) ядер"

        return (
            low: "\(lowLabel) - минимум нагрева и тишина. Хватает для 1080p и аппаратного 4K, но тяжелые раздачи буферизуются чуть дольше.",
            mid: "\(midLabel) - баланс температуры и скорости. Спокойно тянет 4K-торренты без кипятка.",
            high: "\(highLabel) - максимум скорости буферизации и программного декодирования, но процессор заметно греется."
        )
    }
}

// расчет системной оперативной памяти и лимитов буфера torrserver
enum RamBufferPolicy {
    static let presetsMB: [Int] = [64, 128, 256, 512]
    static let minBufferMB: Int = 64
    static let stepMB: Int = 32
    static let standardBufferMB: Int = 256

    static var totalSystemRamGB: Int {
        let bytes = ProcessInfo.processInfo.physicalMemory
        let gb = Double(bytes) / 1_073_741_824.0
        return max(4, Int(gb.rounded()))
    }

    // верхний предел буфера от общей озу системы (безопасно до 25% памяти, потолок 2048 мб)
    static var maxBufferMB: Int {
        let quarterMB = (totalSystemRamGB * 1024) / 4
        let aligned = (quarterMB / stepMB) * stepMB
        return min(2048, max(512, aligned))
    }

    static func clamped(_ valueMB: Int) -> Int {
        let clampedVal = min(maxBufferMB, max(minBufferMB, valueMB))
        let snapped = Int((Double(clampedVal) / Double(stepMB)).rounded()) * stepMB
        return min(maxBufferMB, max(minBufferMB, snapped))
    }

    static func isPreset(_ valueMB: Int) -> Bool {
        presetsMB.contains(valueMB)
    }
}

// политика ручного и пресетного лимита скорости канала (мб/с, 0 = без лимита)
enum DownloadRatePolicy {
    static let minLimitMB: Int = 2
    static let maxFiniteLimitMB: Int = 50
    static let unlimitedSliderValue: Int = 52
    static let stepMB: Int = 2

    static func presetLimitMB(for mode: PerformanceMode) -> Int {
        switch mode {
        case .eco: return 8
        case .balanced: return 16
        case .full: return 0
        }
    }

    static func sliderValue(for limitMB: Int) -> Double {
        if limitMB <= 0 { return Double(unlimitedSliderValue) }
        return Double(clampedFinite(limitMB))
    }

    static func limitMB(from sliderValue: Double) -> Int {
        let rounded = Int(sliderValue.rounded())
        if rounded >= unlimitedSliderValue { return 0 }
        return clampedFinite(rounded)
    }

    static func clampedFinite(_ value: Int) -> Int {
        let clamped = min(maxFiniteLimitMB, max(minLimitMB, value))
        let snapped = Int((Double(clamped) / Double(stepMB)).rounded()) * stepMB
        return min(maxFiniteLimitMB, max(minLimitMB, snapped))
    }

    static func label(for limitMB: Int) -> String {
        limitMB <= 0 ? "Без лимита" : "\(limitMB) МБ/с"
    }
}

// предкомпилированные регулярки и кэш парсинга серий
private final class EpisodeRangeBox: NSObject {
    let range: (Int, Int)?
    init(_ range: (Int, Int)?) { self.range = range }
}

private final class VideoFilesBox: NSObject {
    let files: [TorrentFileStat]
    init(_ files: [TorrentFileStat]) { self.files = files }
}

private enum TorrentParseCache {
    static let cleanRegex = try? NSRegularExpression(
        pattern: #"(?i)\b(?:dv\d+(?:\.\d+)?|h\.?26[45]|x26[45]|av1|2160p|1080p|720p|4k|10-?bit|hdr\d*)\b"#
    )
    static let rangeRegex = try? NSRegularExpression(
        pattern: #"(?:^|[\s\[\(\-_])(\d{1,4})\s*[-–]\s*(\d{1,4})(?:$|[\s\]\)\-_\.])"#
    )
    static let singleRegexes: [NSRegularExpression] = [
        #"(?i)(?:s\d{1,2}e|ep?\.?\s*|серия\s*|episode\s*)(\d{1,4})"#,
        #"(?:^|[\s\[\(\-_])(\d{1,4})(?:v\d)?(?:[\s\]\)\-_\.]|$)"#
    ].compactMap { try? NSRegularExpression(pattern: $0) }

    static let episodeRangeCache: NSCache<NSString, EpisodeRangeBox> = {
        let c = NSCache<NSString, EpisodeRangeBox>()
        c.countLimit = 4096
        return c
    }()

    static let videoFilesCache: NSCache<NSString, VideoFilesBox> = {
        let c = NSCache<NSString, VideoFilesBox>()
        c.countLimit = 512
        return c
    }()
}

// файл внутри торрента
struct TorrentFileStat: Codable, Identifiable, Hashable {
    let id: Int
    let path: String
    let length: Int64

    var fileName: String {
        (path as NSString).lastPathComponent
    }

    var isVideo: Bool {
        let ext = (path as NSString).pathExtension.lowercased()
        return ["mkv", "mp4", "avi", "mov", "webm", "m4v", "ts", "m2ts"].contains(ext)
    }

    var formattedSize: String {
        ByteCountFormatter.string(fromByteCount: length, countStyle: .file)
    }

    // диапазон серий (например 71-80 или одиночная серия) с кэшем
    var episodeRange: (Int, Int)? {
        let cacheKey = fileName as NSString
        if let cached = TorrentParseCache.episodeRangeCache.object(forKey: cacheKey) {
            return cached.range
        }

        let parsed: (Int, Int)? = {
            let nsName = fileName as NSString
            let cleanName: String
            if let cleanRegex = TorrentParseCache.cleanRegex {
                cleanName = cleanRegex.stringByReplacingMatches(
                    in: fileName,
                    range: NSRange(location: 0, length: nsName.length),
                    withTemplate: " "
                )
            } else {
                cleanName = fileName
            }

            // сначала проверяем диапазон вида 01-10, 71-80, 177-190
            if let regex = TorrentParseCache.rangeRegex,
               let match = regex.firstMatch(in: cleanName, range: NSRange(cleanName.startIndex..., in: cleanName)),
               match.numberOfRanges > 2,
               let r1 = Range(match.range(at: 1), in: cleanName),
               let r2 = Range(match.range(at: 2), in: cleanName),
               let start = Int(cleanName[r1]),
               let end = Int(cleanName[r2]),
               start < end, end < 1900 {
                return (start, end)
            }

            // одиночный номер серии
            for regex in TorrentParseCache.singleRegexes {
                if let match = regex.firstMatch(in: cleanName, range: NSRange(cleanName.startIndex..., in: cleanName)),
                   match.numberOfRanges > 1,
                   let r = Range(match.range(at: 1), in: cleanName),
                   let num = Int(cleanName[r]),
                   num < 1900 {
                    return (num, num)
                }
            }
            return nil
        }()

        TorrentParseCache.episodeRangeCache.setObject(EpisodeRangeBox(parsed), forKey: cacheKey)
        return parsed
    }

    var episodeLabel: String? {
        guard let (a, b) = episodeRange else { return nil }
        return a == b ? "Серия \(a)" : "Серии \(a)-\(b)"
    }

    var shortBadge: String {
        guard let (a, b) = episodeRange else { return "#\(id)" }
        return a == b ? "\(a)" : "\(a)-\(b)"
    }

    var isMultiEpisodePack: Bool {
        guard let (a, b) = episodeRange else { return false }
        return b > a && (b - a) <= 50
    }

    var individualEpisodes: [Int] {
        guard let (a, b) = episodeRange, b >= a, (b - a) <= 50 else { return [] }
        return Array(a...b)
    }

    // примерное время старта серии внутри склейки
    func estimatedStartSeconds(forEpisode ep: Int, totalDuration: Double?) -> Int {
        guard let (a, b) = episodeRange, b > a, ep >= a, ep <= b else { return 0 }
        let idx = ep - a
        if idx == 0 { return 0 }
        let count = Double(b - a + 1)
        let perEp = (totalDuration ?? (count * 1050.0)) / count
        return max(0, Int(Double(idx) * perEp))
    }

    // определение текущей серии в склейке по позиции плеера
    func episodeForPosition(_ positionSeconds: Double, totalDuration: Double?) -> Int? {
        guard let (a, b) = episodeRange, b > a else { return episodeRange?.0 }
        let count = Double(b - a + 1)
        let dur = totalDuration ?? (count * 1050.0)
        guard dur > 60 else { return a }
        let perEp = dur / count
        let idx = Int(max(0, positionSeconds) / perEp)
        return min(b, max(a, a + idx))
    }

    var fileExtensionUpper: String {
        (path as NSString).pathExtension.uppercased()
    }

    // умный поиск по номеру (74 находит файл 71-80)
    func matchesFilter(_ rawQuery: String) -> Bool {
        let q = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if q.isEmpty { return true }
        if fileName.lowercased().contains(q) { return true }
        if let num = Int(q), let (a, b) = episodeRange {
            return num >= a && num <= b
        }
        return false
    }
}

// метаданные файлов из поля data
struct TorrServerData: Codable {
    let torrServer: TorrServerInner?

    enum CodingKeys: String, CodingKey {
        case torrServer = "TorrServer"
    }
}

struct TorrServerInner: Codable {
    let files: [TorrentFileStat]?

    enum CodingKeys: String, CodingKey {
        case files = "Files"
    }
}

// раздача в библиотеке torrserver
struct TorrentItem: Codable, Identifiable, Hashable {
    let hash: String
    let title: String?
    let name: String?
    let poster: String?
    let data: String?
    let timestamp: Int64?
    let torrentSize: Int64?
    let stat: Int?
    let statString: String?
    let activePeers: Int?
    let totalPeers: Int?
    let connectedSeeders: Int?
    let downloadSpeed: Double?
    let fileStats: [TorrentFileStat]?

    var id: String { hash }

    var displayTitle: String {
        if let t = title, !t.isEmpty { return t }
        if let n = name, !n.isEmpty { return n }
        return hash
    }

    var videoFiles: [TorrentFileStat] {
        let statsCount = fileStats?.count ?? -1
        let dataCount = data?.utf8.count ?? -1
        let cacheKey = "\(hash)#\(statsCount)#\(dataCount)" as NSString
        if let cached = TorrentParseCache.videoFilesCache.object(forKey: cacheKey) {
            return cached.files
        }

        var list = fileStats ?? []
        if list.isEmpty, let dataStr = data, let jsonData = dataStr.data(using: .utf8),
           let parsed = try? JSONDecoder().decode(TorrServerData.self, from: jsonData),
           let files = parsed.torrServer?.files {
            list = files
        }
        let sorted = list
            .filter { $0.isVideo }
            .sorted { a, b in
                a.path.localizedStandardCompare(b.path) == .orderedAscending
            }
        if !sorted.isEmpty {
            TorrentParseCache.videoFilesCache.setObject(VideoFilesBox(sorted), forKey: cacheKey)
        }
        return sorted
    }

    var formattedTotalSize: String {
        guard let size = torrentSize, size > 0 else { return "" }
        return ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
    }

    enum CodingKeys: String, CodingKey {
        case hash, title, name, poster, data, timestamp, stat
        case torrentSize = "torrent_size"
        case statString = "stat_string"
        case activePeers = "active_peers"
        case totalPeers = "total_peers"
        case connectedSeeders = "connected_seeders"
        case downloadSpeed = "download_speed"
        case fileStats = "file_stats"
    }
}

// результат поиска торрентов
struct SearchResult: Identifiable, Hashable {
    let id = UUID()
    let title: String
    let magnet: String
    let size: String
    let seeders: Int
    let peers: Int
    let source: String
}

// ответ поиска встроенного rutor в torrserver
struct TorrServerSearchItem: Codable {
    let title: String?
    let name: String?
    let size: String?
    let magnet: String?
    let seed: Int?
    let peer: Int?
    let tracker: String?

    enum CodingKeys: String, CodingKey {
        case title = "Title"
        case name = "Name"
        case size = "Size"
        case magnet = "Magnet"
        case seed = "Seed"
        case peer = "Peer"
        case tracker = "Tracker"
    }
}

// ответ поиска jacred
struct JacRedItem: Codable {
    let title: String?
    let magnet: String?
    let sizeName: String?
    let sid: Int?
    let pir: Int?
    let tracker: String?
}

// запланированное аниме из поиска (без торрента)
struct PlannedAnime: Codable, Identifiable, Hashable {
    let id: Int
    let title: String
    let originalTitle: String
    let posterURL: String?
    let score: String?
    let year: String?
}

// прогресс и статус по раздаче и отдельным сериям
struct TorrentProgress: Codable, Hashable {
    var lastFileId: Int?
    var lastEpisodeNumber: Int?
    var lastPositionSeconds: Int?
    var watchedFileIds: Set<Int> = []
    var watchedEpisodes: Set<Int> = []
    var episodeStatuses: [Int: WatchStatus] = [:]
    var fileStatuses: [Int: WatchStatus] = [:]
    var episodePositions: [Int: Int] = [:]
    var filePositions: [Int: Int] = [:]
    var status: WatchStatus = .watching
    var updatedAt: Date = Date()

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.lastFileId = try? c.decode(Int.self, forKey: .lastFileId)
        self.lastEpisodeNumber = try? c.decode(Int.self, forKey: .lastEpisodeNumber)
        self.lastPositionSeconds = try? c.decode(Int.self, forKey: .lastPositionSeconds)
        self.watchedFileIds = (try? c.decode(Set<Int>.self, forKey: .watchedFileIds)) ?? []
        self.watchedEpisodes = (try? c.decode(Set<Int>.self, forKey: .watchedEpisodes)) ?? []
        self.episodeStatuses = (try? c.decode([Int: WatchStatus].self, forKey: .episodeStatuses)) ?? [:]
        self.fileStatuses = (try? c.decode([Int: WatchStatus].self, forKey: .fileStatuses)) ?? [:]
        self.episodePositions = (try? c.decode([Int: Int].self, forKey: .episodePositions)) ?? [:]
        self.filePositions = (try? c.decode([Int: Int].self, forKey: .filePositions)) ?? [:]
        self.status = (try? c.decode(WatchStatus.self, forKey: .status)) ?? .watching
        self.updatedAt = (try? c.decode(Date.self, forKey: .updatedAt)) ?? Date()
    }
}

// режимы правой панели (вместо отдельных модальных окон)
enum DetailSection: Equatable {
    case home
    case torrent
    case search
    case settings
    case online(animeId: Int, title: String, posterURL: URL?)
}

// сохраненная закладка на конкретную серию и время
struct BookmarkItem: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    let torrentHash: String
    let torrentTitle: String
    let fileId: Int
    let episodeNumber: Int
    let positionSeconds: Int
    let createdAt: Date
}

// сохраняемое состояние приложения (включая локальный кэш библиотеки, постеры и закладки)
struct AppState: Codable {
    var progress: [String: TorrentProgress] = [:]
    var plannedAnimes: [PlannedAnime] = []
    var bookmarks: [BookmarkItem] = []
    var cachedTorrents: [TorrentItem] = []
    var fileDurations: [String: Double] = [:]
    var torrentPosters: [String: String] = [:]
    var jacredUrl: String = "https://jacred.xyz"
    var jacredMirrorUrl: String = ""
    var cacheSizeMB: Int = RamBufferPolicy.standardBufferMB
    var useDiskCache: Bool = false
    var autoCheckUpdates: Bool = true
    var selectedIconId: String = IconManager.defaultIconId
    var themeMode: AppThemeMode = .system
    var showAllTab: Bool = false
    var metadataProvider: MetadataProvider = .yummyanime
    var lightweightMode: Bool = true
    var performanceMode: PerformanceMode = .balanced
    var cpuCoreLimit: Int = CpuCorePolicy.standardCores
    var isManualCpuMode: Bool = false
    var downloadRateLimitMB: Int = DownloadRatePolicy.presetLimitMB(for: .balanced)
    var isManualRateLimit: Bool = false
    var lazyTorrServerStart: Bool = true
    var activeWorkspace: AppWorkspace = .torrents
    var combineWorkspaces: Bool = false
    var sortOrder: LibrarySortOrder = .updatedAt
    var yummyLibrary: [YummyLibraryEntry] = []
    var yummyProfile: YummyProfile = YummyProfile()
    var disableAnimations: Bool = false
    var showTimecodesButton: Bool = false

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.progress = (try? c.decode([String: TorrentProgress].self, forKey: .progress)) ?? [:]
        self.plannedAnimes = (try? c.decode([PlannedAnime].self, forKey: .plannedAnimes)) ?? []
        self.bookmarks = (try? c.decode([BookmarkItem].self, forKey: .bookmarks)) ?? []
        self.cachedTorrents = (try? c.decode([TorrentItem].self, forKey: .cachedTorrents)) ?? []
        self.fileDurations = (try? c.decode([String: Double].self, forKey: .fileDurations)) ?? [:]
        self.torrentPosters = (try? c.decode([String: String].self, forKey: .torrentPosters)) ?? [:]
        self.jacredUrl = (try? c.decode(String.self, forKey: .jacredUrl)) ?? "https://jacred.xyz"
        self.jacredMirrorUrl = (try? c.decode(String.self, forKey: .jacredMirrorUrl)) ?? ""
        let decodedCache = (try? c.decode(Int.self, forKey: .cacheSizeMB)) ?? RamBufferPolicy.standardBufferMB
        self.cacheSizeMB = RamBufferPolicy.clamped(decodedCache)
        self.useDiskCache = (try? c.decode(Bool.self, forKey: .useDiskCache)) ?? false
        self.autoCheckUpdates = (try? c.decode(Bool.self, forKey: .autoCheckUpdates)) ?? true
        self.selectedIconId = (try? c.decode(String.self, forKey: .selectedIconId)) ?? IconManager.defaultIconId
        self.themeMode = (try? c.decode(AppThemeMode.self, forKey: .themeMode)) ?? .system
        self.showAllTab = (try? c.decode(Bool.self, forKey: .showAllTab)) ?? false
        self.metadataProvider = (try? c.decode(MetadataProvider.self, forKey: .metadataProvider)) ?? .yummyanime
        let decodedLight = (try? c.decode(Bool.self, forKey: .lightweightMode)) ?? true
        if let decodedMode = try? c.decode(PerformanceMode.self, forKey: .performanceMode) {
            self.performanceMode = decodedMode
            self.lightweightMode = decodedMode.isLowPower
        } else {
            self.performanceMode = decodedLight ? .eco : .balanced
            self.lightweightMode = self.performanceMode.isLowPower
        }
        let decodedCores = (try? c.decode(Int.self, forKey: .cpuCoreLimit)) ?? CpuCorePolicy.presetCores(for: self.performanceMode)
        self.cpuCoreLimit = CpuCorePolicy.clamped(decodedCores)
        if let decodedManual = try? c.decode(Bool.self, forKey: .isManualCpuMode) {
            self.isManualCpuMode = decodedManual
        } else {
            self.isManualCpuMode = (self.cpuCoreLimit != CpuCorePolicy.presetCores(for: self.performanceMode))
        }
        let defaultRate = DownloadRatePolicy.presetLimitMB(for: self.performanceMode)
        if let decodedRate = try? c.decode(Int.self, forKey: .downloadRateLimitMB) {
            self.downloadRateLimitMB = decodedRate <= 0 ? 0 : DownloadRatePolicy.clampedFinite(decodedRate)
        } else {
            self.downloadRateLimitMB = defaultRate
        }
        if let decodedManualRate = try? c.decode(Bool.self, forKey: .isManualRateLimit) {
            self.isManualRateLimit = decodedManualRate
        } else {
            self.isManualRateLimit = (self.downloadRateLimitMB != defaultRate)
        }
        self.lazyTorrServerStart = (try? c.decode(Bool.self, forKey: .lazyTorrServerStart)) ?? true
        self.activeWorkspace = (try? c.decode(AppWorkspace.self, forKey: .activeWorkspace)) ?? .torrents
        self.combineWorkspaces = (try? c.decode(Bool.self, forKey: .combineWorkspaces)) ?? false
        self.sortOrder = (try? c.decode(LibrarySortOrder.self, forKey: .sortOrder)) ?? .updatedAt
        self.yummyLibrary = (try? c.decode([YummyLibraryEntry].self, forKey: .yummyLibrary)) ?? []
        self.yummyProfile = (try? c.decode(YummyProfile.self, forKey: .yummyProfile)) ?? YummyProfile()
        self.disableAnimations = (try? c.decode(Bool.self, forKey: .disableAnimations)) ?? false
        self.showTimecodesButton = (try? c.decode(Bool.self, forKey: .showTimecodesButton)) ?? false
    }
}

// карточка аниме (единая модель для yummyanime, aniliberty и shikimori)
struct ShikimoriImage: Codable, Hashable {
    let original: String?
    let preview: String?
}

struct ShikimoriAnime: Codable, Identifiable, Hashable {
    let id: Int
    let name: String
    let russian: String?
    let image: ShikimoriImage?
    let kind: String?
    let score: String?
    let status: String?
    let episodes: Int?
    let episodesAired: Int?
    let airedOn: String?
    var yummyId: Int? = nil
    var descriptionText: String? = nil
    var sourceProvider: MetadataProvider? = nil

    var displayTitle: String {
        if let ru = russian, !ru.isEmpty { return ru }
        return name
    }

    var previewURL: URL? {
        guard let path = image?.preview ?? image?.original else { return nil }
        return Self.resolveURL(path)
    }

    var originalURL: URL? {
        guard let path = image?.original ?? image?.preview else { return nil }
        return Self.resolveURL(path)
    }

    private static func resolveURL(_ raw: String) -> URL? {
        if raw.hasPrefix("http://") || raw.hasPrefix("https://") {
            return URL(string: raw)
        }
        if raw.hasPrefix("//") {
            return URL(string: "https:\(raw)")
        }
        return URL(string: "https://shikimori.io\(raw)")
    }

    var yearText: String {
        guard let aired = airedOn, aired.count >= 4 else { return "" }
        return String(aired.prefix(4))
    }

    var episodesText: String {
        if let ep = episodes, ep > 0 { return "\(ep) сер." }
        if let aired = episodesAired, aired > 0 { return "\(aired)+ сер." }
        return ""
    }

    enum CodingKeys: String, CodingKey {
        case id, name, russian, image, kind, score, status, episodes
        case episodesAired = "episodes_aired"
        case airedOn = "aired_on"
    }
}
