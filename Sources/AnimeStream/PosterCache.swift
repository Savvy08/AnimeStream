import AppKit
import CryptoKit
import SwiftUI

// локальный кэш постеров на диске и в памяти (работает без vpn и в офлайне)
final class PosterCache {
    static let shared = PosterCache()

    private let memCache = NSCache<NSString, NSImage>()
    private let dirURL: URL
    private let session: URLSession

    private init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        self.dirURL = appSupport.appendingPathComponent("AnimeStream/posters", isDirectory: true)
        try? FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)

        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 10
        cfg.timeoutIntervalForResource = 15
        self.session = URLSession(configuration: cfg)
    }

    func normalizedURL(_ url: URL) -> URL {
        let str = url.absoluteString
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

    func cachedImage(for url: URL) -> NSImage? {
        let key = normalizedURL(url).absoluteString as NSString
        if let img = memCache.object(forKey: key) {
            return img
        }
        let path = fileURL(for: url)
        if let data = try? Data(contentsOf: path), let img = NSImage(data: data) {
            memCache.setObject(img, forKey: key)
            return img
        }
        return nil
    }

    func loadImage(for url: URL) async -> NSImage? {
        if let cached = cachedImage(for: url) {
            return cached
        }
        let norm = normalizedURL(url)
        var req = URLRequest(url: norm)
        req.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")
        req.setValue("image/webp,image/png,image/jpeg,*/*;q=0.8", forHTTPHeaderField: "Accept")
        do {
            let (data, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse, http.statusCode == 200,
                  let img = NSImage(data: data) else {
                return nil
            }
            let path = fileURL(for: norm)
            try? data.write(to: path, options: .atomic)
            memCache.setObject(img, forKey: norm.absoluteString as NSString)
            return img
        } catch {
            return nil
        }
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

// swiftui-компонент постера с локальным кэшированием
struct CachedPosterView: View {
    let url: URL?
    @State private var image: NSImage?

    var body: some View {
        Group {
            if let img = image ?? url.flatMap({ PosterCache.shared.cachedImage(for: $0) }) {
                Image(nsImage: img)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                ZStack {
                    Color.secondary.opacity(0.14)
                    Image(systemName: "film")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .task(id: url) {
            guard let url else {
                image = nil
                return
            }
            if let cached = PosterCache.shared.cachedImage(for: url) {
                image = cached
                return
            }
            image = await PosterCache.shared.loadImage(for: url)
        }
    }
}
