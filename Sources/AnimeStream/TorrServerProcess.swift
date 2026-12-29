import Foundation

// управление встроенным процессом torrserver
final class TorrServerProcess {
    let port: Int
    private var process: Process?
    private let dataDir: URL

    init(port: Int = 18095) {
        self.port = port
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        self.dataDir = appSupport.appendingPathComponent("AnimeStream/torrserver", isDirectory: true)
    }

    // поиск бинарника в бандле или папке проекта
    func locateBinary() -> URL? {
        if let resUrl = Bundle.main.resourceURL {
            let bundled = resUrl.appendingPathComponent("bin/TorrServer")
            if FileManager.default.isExecutableFile(atPath: bundled.path) {
                return bundled
            }
        }
        let cwd = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let local = cwd.appendingPathComponent("Resources/bin/TorrServer")
        if FileManager.default.isExecutableFile(atPath: local.path) {
            return local
        }
        return nil
    }

    func start() throws {
        if let proc = process, proc.isRunning { return }
        guard let binary = locateBinary() else {
            throw NSError(
                domain: "TorrServer",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "Бинарник TorrServer не найден"]
            )
        }

        try FileManager.default.createDirectory(at: dataDir, withIntermediateDirectories: true)

        let proc = Process()
        proc.executableURL = binary
        proc.arguments = [
            "-p", String(port),
            "-i", "127.0.0.1",
            "-d", dataDir.path
        ]
        proc.standardOutput = FileHandle.nullDevice
        proc.standardError = FileHandle.nullDevice
        try proc.run()
        self.process = proc
    }

    func stop() {
        guard let proc = process else { return }
        if proc.isRunning {
            proc.terminate()
            proc.waitUntilExit()
        }
        process = nil
    }

    deinit {
        stop()
    }
}
