import AppKit
import Foundation

struct MacUpdateInfo: Equatable {
    let version: String
    let tagName: String
    let assetName: String
    let downloadURL: URL
    let sizeBytes: Int64
}

// проверка и обновление приложения из github releases
@MainActor
final class AppUpdater: ObservableObject {
    static let shared = AppUpdater()

    @Published var isChecking = false
    @Published var isDownloading = false
    @Published var progress: Double = 0
    @Published var available: MacUpdateInfo?
    @Published var statusMessage: String?

    private var didAutoCheck = false
    private static let latestURL = URL(string: "https://api.github.com/repos/Savvy08/AnimeStream/releases/latest")!
    private static let allowedPrefix = "https://github.com/Savvy08/AnimeStream/releases/download/"

    var currentVersion: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "1.2.0"
    }

    // тихая автоматическая проверка один раз при старте без лишних сообщений при актуальной версии
    func checkForUpdatesSilently() async {
        guard !didAutoCheck, !isChecking, !isDownloading else { return }
        didAutoCheck = true
        await checkForUpdates(silentIfUpToDate: true)
    }

    func checkForUpdates(silentIfUpToDate: Bool = false) async {
        guard !isChecking && !isDownloading else { return }
        isChecking = true
        if !silentIfUpToDate {
            statusMessage = nil
        }
        defer { isChecking = false }

        do {
            var req = URLRequest(url: Self.latestURL)
            req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            req.setValue("AnimeStream-macOS/\(currentVersion)", forHTTPHeaderField: "User-Agent")
            let (data, response) = try await URLSession.shared.data(for: req)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                if !silentIfUpToDate {
                    let code = (response as? HTTPURLResponse)?.statusCode ?? 0
                    statusMessage = "Ошибка GitHub: HTTP \(code)"
                }
                return
            }
            guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let tag = json["tag_name"] as? String,
                  let assets = json["assets"] as? [[String: Any]] else {
                if !silentIfUpToDate {
                    statusMessage = "Некорректный ответ GitHub"
                }
                return
            }
            let remoteVersion = tag.trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: "^[vV]", with: "", options: .regularExpression)

            guard Self.isNewer(remoteVersion, than: currentVersion) else {
                available = nil
                if !silentIfUpToDate {
                    statusMessage = "У вас последняя версия"
                }
                return
            }

            let match = assets.first { item in
                guard let name = item["name"] as? String,
                      let rawURL = item["browser_download_url"] as? String else { return false }
                return name.hasSuffix("-macOS.zip")
                    && !name.contains("Web")
                    && rawURL.hasPrefix(Self.allowedPrefix)
            }
            guard let item = match,
                  let name = item["name"] as? String,
                  let rawURL = item["browser_download_url"] as? String,
                  let url = URL(string: rawURL) else {
                available = nil
                if !silentIfUpToDate {
                    statusMessage = "В релизе v\(remoteVersion) нет архива macOS"
                }
                return
            }

            let size = (item["size"] as? NSNumber)?.int64Value ?? 0
            available = MacUpdateInfo(
                version: remoteVersion,
                tagName: tag,
                assetName: name,
                downloadURL: url,
                sizeBytes: size
            )
            statusMessage = "Доступна версия \(remoteVersion)"
            AppLogger.shared.info("Найдено обновление macOS: v\(remoteVersion)")
        } catch {
            if !silentIfUpToDate {
                statusMessage = "Ошибка проверки: \(error.localizedDescription)"
            }
        }
    }

    func downloadAndInstall() async {
        guard let info = available, !isDownloading else { return }
        let bundleURL = Bundle.main.bundleURL
        guard bundleURL.pathExtension == "app" else {
            statusMessage = "Автообновление работает только из .app"
            return
        }
        let parentURL = bundleURL.deletingLastPathComponent()
        guard FileManager.default.isWritableFile(atPath: parentURL.path) else {
            statusMessage = "Нет прав на запись в \(parentURL.path)"
            return
        }

        isDownloading = true
        progress = 0
        statusMessage = "Загрузка \(info.version)..."

        let fm = FileManager.default
        let workDir = fm.temporaryDirectory.appendingPathComponent("animestream-update-\(UUID().uuidString)", isDirectory: true)
        let zipURL = workDir.appendingPathComponent("update.zip")
        let extractURL = workDir.appendingPathComponent("extracted", isDirectory: true)

        do {
            try fm.createDirectory(at: extractURL, withIntermediateDirectories: true)

            var req = URLRequest(url: info.downloadURL)
            req.setValue("AnimeStream-macOS/\(currentVersion)", forHTTPHeaderField: "User-Agent")
            let (asyncBytes, response) = try await URLSession.shared.bytes(for: req)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                throw NSError(domain: "Updater", code: 1, userInfo: [NSLocalizedDescriptionKey: "Не удалось скачать архив"])
            }
            let total = max(http.expectedContentLength, info.sizeBytes)
            fm.createFile(atPath: zipURL.path, contents: nil)
            let handle = try FileHandle(forWritingTo: zipURL)
            defer { try? handle.close() }

            var buffer = Data()
            buffer.reserveCapacity(65_536)
            var downloaded: Int64 = 0
            for try await byte in asyncBytes {
                buffer.append(byte)
                if buffer.count >= 65_536 {
                    handle.write(buffer)
                    downloaded += Int64(buffer.count)
                    buffer.removeAll(keepingCapacity: true)
                    if total > 0 {
                        progress = min(Double(downloaded) / Double(total), 1.0)
                    }
                }
            }
            if !buffer.isEmpty {
                handle.write(buffer)
                downloaded += Int64(buffer.count)
            }
            progress = 1.0
            statusMessage = "Распаковка..."

            let ditto = Process()
            ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            ditto.arguments = ["-xk", zipURL.path, extractURL.path]
            try ditto.run()
            ditto.waitUntilExit()
            guard ditto.terminationStatus == 0 else {
                throw NSError(domain: "Updater", code: 2, userInfo: [NSLocalizedDescriptionKey: "Ошибка распаковки архива"])
            }

            let newAppURL = extractURL.appendingPathComponent("AnimeStream.app", isDirectory: true)
            let newExecURL = newAppURL.appendingPathComponent("Contents/MacOS/AnimeStream")
            guard fm.fileExists(atPath: newExecURL.path) else {
                throw NSError(domain: "Updater", code: 3, userInfo: [NSLocalizedDescriptionKey: "В архиве не найден AnimeStream.app"])
            }

            // замена бандла после выхода, state.json в Application Support не трогаем
            let scriptURL = workDir.appendingPathComponent("apply_update.sh")
            let pid = ProcessInfo.processInfo.processIdentifier
            let script = """
            #!/bin/sh
            PID="$1"
            SRC="$2"
            DST="$3"
            WORK="$4"
            while kill -0 "$PID" 2>/dev/null; do
              sleep 0.2
            done
            sleep 0.5
            rm -rf "$DST" && mv "$SRC" "$DST" && xattr -cr "$DST" && open "$DST"
            rm -rf "$WORK"
            """
            try script.write(to: scriptURL, atomically: true, encoding: .utf8)
            try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)

            statusMessage = "Перезапуск..."
            let helper = Process()
            helper.executableURL = URL(fileURLWithPath: "/bin/sh")
            helper.arguments = [scriptURL.path, String(pid), newAppURL.path, bundleURL.path, workDir.path]
            try helper.run()

            AppLogger.shared.info("Запущено обновление macOS до v\(info.version)")
            NSApp.terminate(nil)
        } catch {
            try? fm.removeItem(at: workDir)
            isDownloading = false
            statusMessage = "Ошибка обновления: \(error.localizedDescription)"
            AppLogger.shared.error("Ошибка обновления macOS: \(error.localizedDescription)")
        }
    }

    static func isNewer(_ remote: String, than current: String) -> Bool {
        let r = remote.split(whereSeparator: { $0 == "." || $0 == "-" || $0 == "+" }).compactMap { Int($0) }
        let c = current.split(whereSeparator: { $0 == "." || $0 == "-" || $0 == "+" }).compactMap { Int($0) }
        let count = max(r.count, c.count)
        for i in 0..<count {
            let rv = i < r.count ? r[i] : 0
            let cv = i < c.count ? c[i] : 0
            if rv != cv { return rv > cv }
        }
        return false
    }
}
