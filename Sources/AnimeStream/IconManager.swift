import AppKit
import Foundation

// описание доступной иконки приложения
struct AppIconOption: Identifiable, Hashable {
    let id: String
    let title: String
    let category: String
}

// кэшируемый загрузчик иконок (без лагов при скролле настроек)
enum IconManager {
    static let defaultIconId = "light_ice_flat"

    private static var thumbnailCache: [String: NSImage] = [:]

    static let allOptions: [AppIconOption] = [
        AppIconOption(id: "user_5", title: "Катана A", category: "Подборка"),
        AppIconOption(id: "user_4", title: "Кицунэ", category: "Подборка"),
        AppIconOption(id: "user_2", title: "Сакура и луна", category: "Подборка"),
        AppIconOption(id: "user_1", title: "Аниме 1", category: "Подборка"),
        AppIconOption(id: "user_3", title: "Аниме 2", category: "Подборка"),

        AppIconOption(id: "light_ice_flat", title: "Лед и сапфир", category: "Обычные"),
        AppIconOption(id: "gen_minimal_1", title: "Обсидиан", category: "Обычные"),
        AppIconOption(id: "gen_minimal_2", title: "Кармин", category: "Обычные"),

        AppIconOption(id: "gen_anime_1", title: "Тории и луна", category: "Аниме"),
        AppIconOption(id: "gen_anime_2", title: "Киберпанк", category: "Аниме"),

        AppIconOption(id: "gen_girl_1", title: "Серебро", category: "Аниме-девушки"),
        AppIconOption(id: "gen_girl_2", title: "Сапфир", category: "Аниме-девушки")
    ]

    static let categories: [String] = [
        "Обычные",
        "Подборка",
        "Аниме",
        "Аниме-девушки"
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

    // легкое кэшированное превью 112x112 для плавного скролла
    static func thumbnail(for iconId: String) -> NSImage? {
        if let cached = thumbnailCache[iconId] {
            return cached
        }
        guard let full = loadFullImage(for: iconId) else { return nil }
        let targetSize = NSSize(width: 112, height: 112)
        let thumb = NSImage(size: targetSize)
        thumb.lockFocus()
        NSGraphicsContext.current?.imageInterpolation = .high
        full.draw(in: NSRect(origin: .zero, size: targetSize), from: .zero, operation: .copy, fraction: 1.0)
        thumb.unlockFocus()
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
