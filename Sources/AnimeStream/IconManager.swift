import AppKit
import Foundation
import ImageIO

// описание доступной иконки приложения
struct AppIconOption: Identifiable, Hashable {
    let id: String
    let title: String
    let category: String
}

// кэшируемый загрузчик иконок через cgimagesource (минимальный расход ram)
enum IconManager {
    static let defaultIconId = "light_ice_flat"

    private static var thumbnailCache: [String: NSImage] = [:]

    static let allOptions: [AppIconOption] = [
        AppIconOption(id: "light_ice_flat", title: "Лед и сапфир", category: "Обычные"),
        AppIconOption(id: "gen_minimal_1", title: "Обсидиан", category: "Обычные"),
        AppIconOption(id: "gen_minimal_2", title: "Кармин", category: "Обычные"),

        AppIconOption(id: "user_5", title: "Катана A", category: "Подборка"),
        AppIconOption(id: "user_4", title: "Кицунэ", category: "Подборка"),
        AppIconOption(id: "user_2", title: "Сакура и луна", category: "Подборка"),
        AppIconOption(id: "user_1", title: "Аниме 1", category: "Подборка"),
        AppIconOption(id: "user_3", title: "Аниме 2", category: "Подборка"),
        AppIconOption(id: "gen_anime_1", title: "Тории и луна", category: "Подборка"),
        AppIconOption(id: "gen_anime_2", title: "Киберпанк", category: "Подборка"),
        AppIconOption(id: "gen_girl_1", title: "Серебро", category: "Подборка"),
        AppIconOption(id: "gen_girl_2", title: "Сапфир", category: "Подборка")
    ]

    static let categories: [String] = [
        "Обычные",
        "Подборка"
    ]

    static func imageURL(for iconId: String) -> URL? {
        if let resUrl = Bundle.main.resourceURL {
            let bundled = resUrl.appendingPathComponent("Icons/\(iconId).png")
            if FileManager.default.fileExists(atPath: bundled.path) {
                return bundled
            }
        }
        let cwd = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let local = cwd.appendingPathComponent("Resources/Icons/\(iconId).png")
        if FileManager.default.fileExists(atPath: local.path) {
            return local
        }
        return nil
    }

    static func loadFullImage(for iconId: String) -> NSImage? {
        guard let url = imageURL(for: iconId) else { return nil }
        return NSImage(contentsOf: url)
    }

    // легкое кэшированное превью 96x96 через imageio без полной распаковки 1024px в ram
    static func thumbnail(for iconId: String) -> NSImage? {
        if let cached = thumbnailCache[iconId] {
            return cached
        }
        guard let url = imageURL(for: iconId) else { return nil }

        let sourceOptions: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, sourceOptions as CFDictionary) else {
            return nil
        }
        let thumbOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 96
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOptions as CFDictionary) else {
            return nil
        }
        let thumb = NSImage(cgImage: cgImage, size: NSSize(width: 48, height: 48))
        thumbnailCache[iconId] = thumb
        return thumb
    }

    @MainActor
    static func apply(iconId: String, persistToBundle: Bool = true) {
        guard let img = loadFullImage(for: iconId) else { return }
        NSApplication.shared.applicationIconImage = img

        let bundlePath = Bundle.main.bundlePath
        guard persistToBundle, bundlePath.hasSuffix(".app") else { return }

        // записываем кастомную иконку в сам .app и обновляем кэш Finder/Dock
        let ok = NSWorkspace.shared.setIcon(img, forFile: bundlePath, options: [])
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: bundlePath)
        AppLogger.shared.info("Иконка '\(iconId)' применена к бандлу: ok=\(ok)")

        // асинхронно обновляем запись в LaunchServices, чтобы после закрытия в Dock оставалась новая иконка
        DispatchQueue.global(qos: .utility).async {
            let lsregister = "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
            if FileManager.default.isExecutableFile(atPath: lsregister) {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: lsregister)
                p.arguments = ["-f", bundlePath]
                p.standardOutput = FileHandle.nullDevice
                p.standardError = FileHandle.nullDevice
                try? p.run()
                p.waitUntilExit()
            }
        }
    }
}
