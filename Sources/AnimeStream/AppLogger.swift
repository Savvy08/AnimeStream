import AppKit
import Foundation

// локальное логирование приложения с автоочисткой и экспортом
final class AppLogger {
    static let shared = AppLogger()

    private let lock = NSLock()
    private let fileURL: URL
    private let maxLines = 800
    private let maxFileBytes: UInt64 = 512 * 1024
    private var lines: [String] = []
    private let timeFormatter: DateFormatter

    private init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = appSupport.appendingPathComponent("AnimeStream", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        self.fileURL = dir.appendingPathComponent("app.log")

        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd HH:mm:ss"
        self.timeFormatter = df

        loadExisting()
    }

    private func loadExisting() {
        guard let data = try? Data(contentsOf: fileURL),
              let content = String(data: data, encoding: .utf8) else { return }
        var loaded = content.components(separatedBy: .newlines).filter { !$0.isEmpty }
        if loaded.count > maxLines {
            loaded = Array(loaded.suffix(maxLines / 2))
            let trimmed = loaded.joined(separator: "\n") + "\n"
            try? trimmed.data(using: .utf8)?.write(to: fileURL, options: .atomic)
        }
        lines = loaded
    }

    func info(_ message: String) {
        append(level: "INFO", message: message)
    }

    func warn(_ message: String) {
        append(level: "WARN", message: message)
    }

    func error(_ message: String) {
        append(level: "ERR", message: message)
    }

    private func append(level: String, message: String) {
        lock.lock()
        defer { lock.unlock() }

        let ts = timeFormatter.string(from: Date())
        let line = "[\(ts)] [\(level)] \(message)"
        lines.append(line)

        if lines.count > maxLines {
            lines = Array(lines.suffix(maxLines / 2))
            rewriteFileLocked()
            return
        }

        if let attrs = try? FileManager.default.attributesOfItem(atPath: fileURL.path),
           let size = attrs[.size] as? UInt64, size > maxFileBytes {
            lines = Array(lines.suffix(maxLines / 2))
            rewriteFileLocked()
            return
        }

        let entry = (line + "\n").data(using: .utf8)!
        if FileManager.default.fileExists(atPath: fileURL.path),
           let handle = try? FileHandle(forWritingTo: fileURL) {
            handle.seekToEndOfFile()
            handle.write(entry)
            try? handle.close()
        } else {
            try? entry.write(to: fileURL, options: .atomic)
        }
    }

    private func rewriteFileLocked() {
        let text = lines.joined(separator: "\n") + (lines.isEmpty ? "" : "\n")
        try? text.data(using: .utf8)?.write(to: fileURL, options: .atomic)
    }

    func allText() -> String {
        lock.lock()
        defer { lock.unlock() }
        if lines.isEmpty { return "Логи пусты." }
        return lines.joined(separator: "\n")
    }

    func lineCount() -> Int {
        lock.lock()
        defer { lock.unlock() }
        return lines.count
    }

    func clear() {
        lock.lock()
        defer { lock.unlock() }
        lines.removeAll()
        try? "".data(using: .utf8)?.write(to: fileURL, options: .atomic)
    }

    @MainActor
    func exportLogFile() -> URL? {
        let panel = NSSavePanel()
        panel.title = "Экспорт логов AnimeStream"
        panel.nameFieldStringValue = "animestream-logs.txt"
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let dest = panel.url else { return nil }
        let content = allText()
        do {
            try content.write(to: dest, atomically: true, encoding: .utf8)
            return dest
        } catch {
            return nil
        }
    }
}
