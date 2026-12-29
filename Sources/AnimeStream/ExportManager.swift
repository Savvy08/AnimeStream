import AppKit
import Foundation
import UniformTypeIdentifiers

// структура резервной копии json
struct AppBackupPayload: Codable {
    let version: Int
    let exportedAt: Date
    let state: AppState
}

// экспорт истории в markdown, резервное копирование и импорт json
@MainActor
enum ExportManager {
    // генерация markdown-отчета по просмотренному, дате, времени и торрентам
    static func generateMarkdown(state: AppState, torrents: [TorrentItem]) -> String {
        let df = DateFormatter()
        df.locale = Locale(identifier: "ru_RU")
        df.dateFormat = "dd.MM.yyyy HH:mm"

        var lines: [String] = []
        lines.append("# История просмотра AnimeStream")
        lines.append("")
        lines.append("Дата экспорта: \(df.string(from: Date()))")
        lines.append("")

        let sections: [(WatchStatus, String)] = [
            (.watching, "Смотрю"),
            (.completed, "Просмотрено"),
            (.planned, "Планы"),
            (.onHold, "Отложено")
        ]

        for (status, header) in sections {
            let sectionTorrents = torrents.filter { (state.progress[$0.hash]?.status ?? .watching) == status }
            let sectionPlans = (status == .planned) ? state.plannedAnimes : []
            guard !sectionTorrents.isEmpty || !sectionPlans.isEmpty else { continue }

            lines.append("## \(header)")
            lines.append("")

            for item in sectionTorrents {
                let prog = state.progress[item.hash]
                let updated = prog.map { df.string(from: $0.updatedAt) } ?? "-"
                lines.append("- **\(item.displayTitle)**")
                if let ep = prog?.lastEpisodeNumber {
                    let posText = prog?.lastPositionSeconds.map { formatTime($0) } ?? ""
                    let posSuffix = posText.isEmpty ? "" : " (остановка: \(posText))"
                    lines.append("  - Текущая серия: \(ep)\(posSuffix)")
                } else if let pos = prog?.lastPositionSeconds, pos > 0 {
                    lines.append("  - Остановка: \(formatTime(pos))")
                }
                if let watchedEps = prog?.watchedEpisodes, !watchedEps.isEmpty {
                    let sorted = watchedEps.sorted().map(String.init).joined(separator: ", ")
                    lines.append("  - Просмотренные серии: \(sorted)")
                } else if let watchedFiles = prog?.watchedFileIds, !watchedFiles.isEmpty {
                    lines.append("  - Просмотрено файлов: \(watchedFiles.count) из \(item.videoFiles.count)")
                }
                lines.append("  - Последняя активность: \(updated)")
                lines.append("  - Торрент (magnet): `magnet:?xt=urn:btih:\(item.hash)`")
            }

            for plan in sectionPlans {
                let meta = [plan.year, plan.score].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
                let suffix = meta.isEmpty ? "" : " (\(meta))"
                lines.append("- **\(plan.title)**\(suffix) - запланировано (Shikimori)")
            }
            lines.append("")
        }

        return lines.joined(separator: "\n")
    }

    static func saveMarkdown(state: AppState, torrents: [TorrentItem]) -> URL? {
        let panel = NSSavePanel()
        panel.title = "Экспорт истории в Markdown"
        panel.nameFieldStringValue = "animestream-history.md"
        panel.allowedContentTypes = [UTType(filenameExtension: "md") ?? .plainText]
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        let content = generateMarkdown(state: state, torrents: torrents)
        do {
            try content.write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch {
            return nil
        }
    }

    static func exportBackup(state: AppState) -> URL? {
        let panel = NSSavePanel()
        panel.title = "Экспорт резервной копии"
        panel.nameFieldStringValue = "animestream-backup.json"
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return nil }

        let payload = AppBackupPayload(version: 1, exportedAt: Date(), state: state)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        do {
            let data = try encoder.encode(payload)
            try data.write(to: url, options: .atomic)
            return url
        } catch {
            return nil
        }
    }

    static func importBackup() -> AppState? {
        let panel = NSOpenPanel()
        panel.title = "Импорт резервной копии (.json)"
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return nil }

        guard let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let payload = try? decoder.decode(AppBackupPayload.self, from: data) {
            return payload.state
        }
        if let direct = try? JSONDecoder().decode(AppState.self, from: data) {
            return direct
        }
        return nil
    }

    private static func formatTime(_ seconds: Int) -> String {
        let h = seconds / 3600
        let m = (seconds % 3600) / 60
        let s = seconds % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%d:%02d", m, s)
    }
}
