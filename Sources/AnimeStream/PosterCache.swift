import AppKit
import CryptoKit
import ImageIO
import SwiftUI

// быстрый локальный кэш постеров с даунсемплингом на фоновом потоке (60 fps скролл)
final class PosterCache: @unchecked Sendable {
    static let shared = PosterCache()

    private let memCache = NSCache<NSString, NSImage>()
    private let dirURL: URL
    private let session: URLSession

    private init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        self.dirURL = appSupport.appendingPathComponent("AnimeStream/posters", isDirectory: true)
        try? FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)

        memCache.countLimit = 220
        memCache.totalCostLimit = 64 * 1024 * 1024

        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 10
        cfg.timeoutIntervalForResource = 15
        self.session = URLSession(configuration: cfg)
    }

    func normalizedURL(_ url: URL) -> URL {
        var str = url.absoluteString
        if str.hasPrefix("//") {
            str = "https:\(str)"
        }
        str = str
            .replacingOccurrences(of: "https://shikimori.one/", with: "https://shikimori.io/")
            .replacingOccurrences(of: "http://shikimori.one/", with: "https://shikimori.io/")
        return URL(string: str) ?? url
    }

    private func fileURL(for url: URL) -> URL {
        let norm = normalizedURL(url).absoluteString
        let digest = SHA256.hash(data: Data(norm.utf8))
        let name = digest.map { String(format: "%02x", $0) }.joined()
        return dirURL.appendingPathComponent("\(name).img")
    }

    // мгновенная проверка только в оперативной памяти (с учетом размера миниатюры)
    func memoryImage(for url: URL, maxPixelSize: Int = 300) -> NSImage? {
        let key = "\(normalizedURL(url).absoluteString)#\(maxPixelSize)" as NSString
        return memCache.object(forKey: key)
    }

    // фоновая загрузка с диска или сети + даунсемплинг под реальный размер карточки
    @MainActor
    func loadThumbnail(for url: URL, maxPixelSize: Int = 300) async -> NSImage? {
        if let cached = memoryImage(for: url, maxPixelSize: maxPixelSize) {
            return cached
        }
        let norm = normalizedURL(url)
        let path = fileURL(for: norm)

        let rawData: Data? = await Task.detached(priority: .userInitiated) { [session] () -> Data? in
            if let diskData = try? Data(contentsOf: path), !diskData.isEmpty {
                return diskData
            }
            var req = URLRequest(url: norm)
            req.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")
            req.setValue("image/jpeg,image/png,image/webp,*/*;q=0.8", forHTTPHeaderField: "Accept")
            if norm.host?.contains("yani.tv") == true {
                req.setValue("https://yummyani.me/", forHTTPHeaderField: "Referer")
            }
            guard let (data, resp) = try? await session.data(for: req),
                  let http = resp as? HTTPURLResponse, http.statusCode == 200, !data.isEmpty else {
                return nil
            }
            try? data.write(to: path, options: .atomic)
            return data
        }.value

        guard let rawData else { return nil }

        let cgThumb: CGImage? = await Task.detached(priority: .userInitiated) {
            Self.downsampleCG(data: rawData, maxPixelSize: maxPixelSize)
        }.value

        let decoded: NSImage?
        if let cgThumb {
            decoded = NSImage(cgImage: cgThumb, size: NSSize(width: cgThumb.width, height: cgThumb.height))
        } else {
            decoded = NSImage(data: rawData)
        }
        guard let decoded else { return nil }
        let key = "\(norm.absoluteString)#\(maxPixelSize)" as NSString
        let cost = Int(decoded.size.width * decoded.size.height * 4)
        memCache.setObject(decoded, forKey: key, cost: cost)
        return decoded
    }

    private static func downsampleCG(data: Data, maxPixelSize: Int) -> CGImage? {
        let cfData = data as CFData
        let sourceOptions: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithData(cfData, sourceOptions as CFDictionary) else {
            return nil
        }
        let thumbOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOptions as CFDictionary)
    }

    func diskCacheSizeBytes() -> Int64 {
        guard let enumerator = FileManager.default.enumerator(at: dirURL, includingPropertiesForKeys: [.fileSizeKey]) else {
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

    func clearCache() {
        memCache.removeAllObjects()
        if let files = try? FileManager.default.contentsOfDirectory(at: dirURL, includingPropertiesForKeys: nil) {
            for f in files {
                try? FileManager.default.removeItem(at: f)
            }
        }
    }
}

// swiftui-компонент постера с асинхронной загрузкой без лагов скролла
struct CachedPosterView: View {
    let url: URL?
    var pixelSize: Int = 300
    @State private var image: NSImage?

    var body: some View {
        Group {
            if let img = image ?? url.flatMap({ PosterCache.shared.memoryImage(for: $0, maxPixelSize: pixelSize) }) {
                Image(nsImage: img)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                ZStack {
                    Color.primary.opacity(0.06)
                    Image(systemName: "film")
                        .font(.caption)
                        .foregroundStyle(.secondary.opacity(0.6))
                }
            }
        }
        .task(id: url) {
            guard let url else {
                image = nil
                return
            }
            if let cached = PosterCache.shared.memoryImage(for: url, maxPixelSize: pixelSize) {
                image = cached
                return
            }
            image = await PosterCache.shared.loadThumbnail(for: url, maxPixelSize: pixelSize)
        }
    }
}
