import AppKit
import Foundation

// запуск потока в iina с принудительной перемоткой и уникальным ipc сокетом
enum IINALauncher {
    static let appPath = "/Applications/IINA.app"
    static let cliPath = "/Applications/IINA.app/Contents/MacOS/iina-cli"

    static var isInstalled: Bool {
        FileManager.default.fileExists(atPath: appPath)
    }

    @discardableResult
    static func open(streamURL: URL, title: String? = nil, startSeconds: Int? = nil, lightweightMode: Bool = false) throws -> String {
        let socketPath = "/tmp/animestream-mpv-\(UUID().uuidString.prefix(8)).sock"
        try? FileManager.default.removeItem(atPath: socketPath)

        if FileManager.default.isExecutableFile(atPath: cliPath) {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: cliPath)
            var args = [
                "--no-stdin",
                "--mpv-resume-playback=no",
                "--mpv-force-seekable=yes",
                "--mpv-network-timeout=90",
                "--mpv-stream-lavf-o=reconnect=1,reconnect_streamed=1,reconnect_delay_max=5",
                "--mpv-cache=yes",
                "--mpv-demuxer-readahead-secs=\(lightweightMode ? 20 : 30)",
                "--mpv-demuxer-max-bytes=\(lightweightMode ? "80MiB" : "150MiB")",
                "--mpv-demuxer-max-back-bytes=\(lightweightMode ? "25MiB" : "50MiB")",
                "--mpv-input-ipc-server=\(socketPath)"
            ]
            if lightweightMode {
                args.append(contentsOf: [
                    "--mpv-hwdec=videotoolbox",
                    "--mpv-scale=bilinear",
                    "--mpv-cscale=bilinear",
                    "--mpv-dscale=bilinear",
                    "--mpv-deband=no",
                    "--mpv-hdr-compute-peak=no",
                    "--mpv-tone-mapping=clip"
                ])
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
            AppLogger.shared.info("IINA запуск: \(streamURL.absoluteString) start=\(startSeconds ?? 0)s light=\(lightweightMode) sock=\(socketPath)")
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
