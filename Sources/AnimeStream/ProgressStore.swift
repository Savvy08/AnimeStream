import Foundation

// хранение прогресса и настроек в json (асинхронная запись без фризов ui)
final class ProgressStore {
    private let fileURL: URL
    private let queue = DispatchQueue(label: "animestream.progress.store", qos: .utility)
    private var pendingWorkItem: DispatchWorkItem?

    init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = appSupport.appendingPathComponent("AnimeStream", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        self.fileURL = dir.appendingPathComponent("state.json")
    }

    func load() -> AppState {
        guard let data = try? Data(contentsOf: fileURL),
              let state = try? JSONDecoder().decode(AppState.self, from: data) else {
            return AppState()
        }
        return state
    }

    func save(_ state: AppState) {
        let url = fileURL
        queue.async { [weak self] in
            self?.pendingWorkItem?.cancel()
            let work = DispatchWorkItem {
                let encoder = JSONEncoder()
                if let data = try? encoder.encode(state) {
                    try? data.write(to: url, options: .atomic)
                }
            }
            self?.pendingWorkItem = work
            self?.queue.asyncAfter(deadline: .now() + 0.5, execute: work)
        }
    }

    // синхронная запись перед выходом из приложения
    func saveImmediately(_ state: AppState) {
        let url = fileURL
        queue.sync {
            pendingWorkItem?.cancel()
            pendingWorkItem = nil
            let encoder = JSONEncoder()
            if let data = try? encoder.encode(state) {
                try? data.write(to: url, options: .atomic)
            }
        }
    }
}
