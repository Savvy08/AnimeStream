import AppKit
import Foundation

// локальное логирование приложения с фоновой записью на диск и автоочисткой
final class AppLogger: @unchecked Sendable {
    static let shared = AppLogger()

    private let lock = NSLock()
    private let ioQueue = DispatchQueue(label: "animestream.logger.io", qos: .utility)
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
            let url = fileURL
            ioQueue.async {
                try? trimmed.data(using: .utf8)?.write(to: url, options: .atomic)
            }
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
        let ts = timeFormatter.string(from: Date())
        let line = "[\(ts)] [\(level)] \(message)"
        lines.append(line)

        let trimmedSnapshot: [String]?
        if lines.count > maxLines {
            lines = Array(lines.suffix(maxLines / 2))
            trimmedSnapshot = lines
        } else {
            trimmedSnapshot = nil
        }
        lock.unlock()

        let url = fileURL
        let maxBytes = maxFileBytes
        ioQueue.async {
            if let snapshot = trimmedSnapshot {
                let text = snapshot.joined(separator: "\n") + (snapshot.isEmpty ? "" : "\n")
                try? text.data(using: .utf8)?.write(to: url, options: .atomic)
                return
            }

            if let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
               let size = attrs[.size] as? UInt64, size > maxBytes {
                let snapshot = self.currentLinesSnapshot()
                let text = snapshot.joined(separator: "\n") + (snapshot.isEmpty ? "" : "\n")
                try? text.data(using: .utf8)?.write(to: url, options: .atomic)
                return
            }

            guard let entry = (line + "\n").data(using: .utf8) else { return }
            if FileManager.default.fileExists(atPath: url.path),
               let handle = try? FileHandle(forWritingTo: url) {
                handle.seekToEndOfFile()
                handle.write(entry)
                try? handle.close()
            } else {
                try? entry.write(to: url, options: .atomic)
            }
        }
    }

    private func currentLinesSnapshot() -> [String] {
        lock.lock()
        defer { lock.unlock() }
        return lines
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
        lines.removeAll()
        lock.unlock()
        let url = fileURL
        ioQueue.async {
            try? "".data(using: .utf8)?.write(to: url, options: .atomic)
        }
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
