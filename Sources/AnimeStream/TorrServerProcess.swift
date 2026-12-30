import Darwin
import Foundation

// управление встроенным процессом torrserver без дублей, зомби и gc-штормов
final class TorrServerProcess: @unchecked Sendable {
    let port: Int
    private let lock = NSLock()
    private var process: Process?
    private let dataDir: URL
    private(set) var activeCpuCores: Int = CpuCorePolicy.standardCores
    private(set) var activeMode: PerformanceMode = .balanced
    private(set) var activeCacheSizeMB: Int = RamBufferPolicy.standardBufferMB

    init(port: Int = 18095) {
        self.port = port
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        self.dataDir = appSupport.appendingPathComponent("AnimeStream/torrserver", isDirectory: true)
    }

    var isRunning: Bool {
        lock.lock()
        defer { lock.unlock() }
        return process?.isRunning == true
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

    func start(cpuCores: Int, mode: PerformanceMode, cacheSizeMB: Int) throws {
        lock.lock()
        if let proc = process, proc.isRunning {
            lock.unlock()
            return
        }
        lock.unlock()

        guard let binary = locateBinary() else {
            throw NSError(
                domain: "TorrServer",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "Бинарник TorrServer не найден"]
            )
        }

        // прибираем осиротевший torrserver на нашем порту перед стартом
        terminateOrphanedOnPort()

        try FileManager.default.createDirectory(at: dataDir, withIntermediateDirectories: true)

        // удаляем тяжелую базу встроенного rutor-поиска, чтобы не индексировалась
        let rutorCache = dataDir.appendingPathComponent("rutor.ls")
        if FileManager.default.fileExists(atPath: rutorCache.path) {
            try? FileManager.default.removeItem(at: rutorCache)
        }

        let clampedCores = CpuCorePolicy.clamped(cpuCores)
        let clampedCache = RamBufferPolicy.clamped(cacheSizeMB)
        let proc = Process()

        // переносим процесс на энергоэффективные e-ядра через системный taskpolicy
        let taskpolicyPath = "/usr/sbin/taskpolicy"
        let baseArgs = [
            binary.path,
            "-p", String(port),
            "-i", "127.0.0.1",
            "-d", dataDir.path
        ]
        if mode != .full && FileManager.default.isExecutableFile(atPath: taskpolicyPath) {
            let qosClamp = (mode == .eco) ? "background" : "utility"
            proc.executableURL = URL(fileURLWithPath: taskpolicyPath)
            proc.arguments = ["-c", qosClamp] + baseArgs
        } else {
            proc.executableURL = binary
            proc.arguments = [
                "-p", String(port),
                "-i", "127.0.0.1",
                "-d", dataDir.path
            ]
        }

        // стандартный gogc=100 и просторный gomemlimit исключают gc-шторм cpu при 4k-кэше
        var env = ProcessInfo.processInfo.environment
        env["GOMAXPROCS"] = String(clampedCores)
        env["GOGC"] = "100"
        let memLimitMB = max(512, clampedCache + 512)
        env["GOMEMLIMIT"] = "\(memLimitMB)MiB"
        proc.environment = env
        proc.standardOutput = FileHandle.nullDevice
        proc.standardError = FileHandle.nullDevice

        try proc.run()

        lock.lock()
        self.process = proc
        self.activeCpuCores = clampedCores
        self.activeMode = mode
        self.activeCacheSizeMB = clampedCache
        lock.unlock()
    }

    // мгновенное переключение привязки к e-ядрам на живом процессе без обрыва потока
    func applyLiveQoS(mode: PerformanceMode) {
        lock.lock()
        guard let proc = process, proc.isRunning else {
            lock.unlock()
            return
        }
        let pid = proc.processIdentifier
        self.activeMode = mode
        lock.unlock()

        let taskpolicyPath = "/usr/sbin/taskpolicy"
        guard FileManager.default.isExecutableFile(atPath: taskpolicyPath) else { return }

        DispatchQueue.global(qos: .utility).async {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: taskpolicyPath)
            if mode == .eco {
                p.arguments = ["-b", "-p", String(pid)]
            } else {
                p.arguments = ["-B", "-p", String(pid)]
            }
            p.standardOutput = FileHandle.nullDevice
            p.standardError = FileHandle.nullDevice
            try? p.run()
            p.waitUntilExit()
        }
    }

    func stop() {
        lock.lock()
        let proc = process
        process = nil
        lock.unlock()

        if let proc, proc.isRunning {
            let pid = proc.processIdentifier
            proc.terminate()
            let deadline = Date().addingTimeInterval(2.0)
            while proc.isRunning && Date() < deadline {
                usleep(50_000)
            }
            if proc.isRunning {
                kill(pid, SIGKILL)
                let killDeadline = Date().addingTimeInterval(0.5)
                while proc.isRunning && Date() < killDeadline {
                    usleep(50_000)
                }
            }
        }

        // страховка от отвязавшихся копий на нашем порту
        terminateOrphanedOnPort()
    }

    // поиск и завершение только нашего torrserver, слушающего локальный порт
    private func terminateOrphanedOnPort() {
        let pids = findTorrServerPidsOnPort()
        guard !pids.isEmpty else { return }
        for pid in pids {
            kill(pid, SIGTERM)
        }
        let deadline = Date().addingTimeInterval(1.5)
        while Date() < deadline {
            if findTorrServerPidsOnPort().isEmpty { return }
            usleep(50_000)
        }
        for pid in findTorrServerPidsOnPort() {
            kill(pid, SIGKILL)
        }
    }

    private func findTorrServerPidsOnPort() -> [pid_t] {
        let lsofPath = "/usr/sbin/lsof"
        guard FileManager.default.isExecutableFile(atPath: lsofPath) else { return [] }

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: lsofPath)
        proc.arguments = ["-n", "-P", "-t", "-iTCP:\(port)", "-sTCP:LISTEN"]
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = FileHandle.nullDevice
        guard (try? proc.run()) != nil else { return [] }
        proc.waitUntilExit()

        let out = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        let rawPids = out
            .split(whereSeparator: { $0.isNewline })
            .compactMap { Int32($0.trimmingCharacters(in: .whitespaces)) }

        var matched: [pid_t] = []
        let myPid = ProcessInfo.processInfo.processIdentifier
        for pid in rawPids where pid > 0 && pid != myPid {
            if isTorrServerProcess(pid: pid) {
                matched.append(pid)
            }
        }
        return matched
    }

    private func isTorrServerProcess(pid: pid_t) -> Bool {
        let ps = Process()
        ps.executableURL = URL(fileURLWithPath: "/bin/ps")
        ps.arguments = ["-p", String(pid), "-o", "args="]
        let pipe = Pipe()
        ps.standardOutput = pipe
        ps.standardError = FileHandle.nullDevice
        guard (try? ps.run()) != nil else { return false }
        ps.waitUntilExit()
        let cmd = (String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? "").lowercased()
        return cmd.contains("torrserver")
    }

    deinit {
        stop()
    }
}
