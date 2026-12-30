import AppKit
import Foundation

// запуск потока в iina в одном окне с лимитом ядер и уникальным ipc сокетом
enum IINALauncher {
    static let appPath = "/Applications/IINA.app"
    static let cliPath = "/Applications/IINA.app/Contents/MacOS/iina-cli"
    static let bundleIdentifier = "com.colliderli.iina"

    static var isInstalled: Bool {
        FileManager.default.fileExists(atPath: appPath)
    }

    // вывод уже открытого окна iina на передний план
    static func activateRunningApp() {
        let apps = NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier)
        if let app = apps.first {
            app.activate(options: [.activateIgnoringOtherApps])
        }
    }

    // удаление забытых mpv сокетов из /tmp
    static func cleanupStaleSockets(except activeSocket: String? = nil) {
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(atPath: "/tmp") else { return }
        for name in entries where name.hasPrefix("animestream-mpv") && name.hasSuffix(".sock") {
            let full = "/tmp/\(name)"
            if full == activeSocket { continue }
            try? fm.removeItem(atPath: full)
        }
    }

    // мягкое закрытие открытых окон iina, запущенных нами, чтобы не плодить копии
    static func closePreviousSession(socketPath: String?) async {
        guard let socketPath else { return }
        let ipc = MpvIPCClient(socketPath: socketPath)
        if ipc.isAlive() {
            ipc.quit()
            let deadline = Date().addingTimeInterval(1.5)
            while Date() < deadline {
                if !ipc.isAlive() { break }
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
        }
        try? FileManager.default.removeItem(atPath: socketPath)
    }

    @discardableResult
    static func open(
        streamURL: URL,
        title: String? = nil,
        startSeconds: Int? = nil,
        performanceMode: PerformanceMode = .balanced,
        cpuCores: Int = CpuCorePolicy.standardCores
    ) throws -> String {
        cleanupStaleSockets()
        let socketPath = "/tmp/animestream-mpv-\(UUID().uuidString.prefix(8)).sock"
        try? FileManager.default.removeItem(atPath: socketPath)

        let clampedCores = CpuCorePolicy.clamped(cpuCores)

        if FileManager.default.isExecutableFile(atPath: cliPath) {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: cliPath)

            let readahead: Int
            let maxBytes: String
            let backBytes: String
            switch performanceMode {
            case .eco:
                readahead = 15
                maxBytes = "64MiB"
                backBytes = "20MiB"
            case .balanced:
                readahead = 20
                maxBytes = "96MiB"
                backBytes = "25MiB"
            case .full:
                readahead = 30
                maxBytes = "150MiB"
                backBytes = "50MiB"
            }

            var args = [
                "--no-stdin",
                "--mpv-resume-playback=no",
                "--mpv-force-seekable=yes",
                "--mpv-network-timeout=90",
                "--mpv-stream-lavf-o=reconnect=1,reconnect_streamed=1,reconnect_delay_max=5",
                "--mpv-cache=yes",
                "--mpv-demuxer-readahead-secs=\(readahead)",
                "--mpv-demuxer-max-bytes=\(maxBytes)",
                "--mpv-demuxer-max-back-bytes=\(backBytes)",
                "--mpv-hwdec=auto-safe",
                "--mpv-vd-lavc-threads=\(clampedCores)",
                "--mpv-input-ipc-server=\(socketPath)"
            ]

            switch performanceMode {
            case .eco:
                args.append(contentsOf: [
                    "--mpv-scale=bilinear",
                    "--mpv-cscale=bilinear",
                    "--mpv-dscale=bilinear",
                    "--mpv-scale-antiring=0",
                    "--mpv-cscale-antiring=0",
                    "--mpv-deband=no",
                    "--mpv-dither-depth=no",
                    "--mpv-correct-downscaling=no",
                    "--mpv-linear-downscaling=no",
                    "--mpv-sigmoid-upscaling=no",
                    "--mpv-hdr-compute-peak=no",
                    "--mpv-tone-mapping=clip",
                    "--mpv-video-sync=audio"
                ])
            case .balanced:
                args.append(contentsOf: [
                    "--mpv-scale=bilinear",
                    "--mpv-cscale=bilinear",
                    "--mpv-dscale=bilinear",
                    "--mpv-deband=no",
                    "--mpv-dither-depth=no",
                    "--mpv-hdr-compute-peak=no",
                    "--mpv-tone-mapping=clip",
                    "--mpv-video-sync=audio"
                ])
            case .full:
                break
            }

            if let startSeconds, startSeconds > 0 {
                args.append("--mpv-start=\(startSeconds)")
            }
            if let title, !title.isEmpty {
                args.append("--mpv-force-media-title=\(title)")
            }
            args.append(streamURL.absoluteString)
            proc.arguments = args
            proc.standardInput = FileHandle.nullDevice
            proc.standardOutput = FileHandle.nullDevice
            proc.standardError = FileHandle.nullDevice
            AppLogger.shared.info("IINA запуск: \(streamURL.absoluteString) start=\(startSeconds ?? 0)s mode=\(performanceMode.rawValue) cores=\(clampedCores) sock=\(socketPath)")
            try proc.run()
            return socketPath
        }

        guard isInstalled else {
            AppLogger.shared.error("IINA не найдена в /Applications/IINA.app")
            throw NSError(
                domain: "IINA",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "IINA не найдена в /Applications/IINA.app"]
            )
        }

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        proc.arguments = ["-a", appPath, streamURL.absoluteString]
        AppLogger.shared.info("IINA open fallback: \(streamURL.absoluteString)")
        try proc.run()
        return socketPath
    }
}
