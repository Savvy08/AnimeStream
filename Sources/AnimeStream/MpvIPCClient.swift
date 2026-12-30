import Darwin
import Foundation

// клиент unix-сокета mpv внутри iina для перемотки и чтения позиции просмотра
final class MpvIPCClient {
    private let socketPath: String

    init(socketPath: String) {
        self.socketPath = socketPath
    }

    // отправка json-команды и чтение одной строки ответа
    func sendCommand(_ command: [Any]) -> [String: Any]? {
        let fd = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        defer { Darwin.close(fd) }

        var tv = timeval(tv_sec: 1, tv_usec: 500_000)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))

        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let pathBytes = Array(socketPath.utf8CString)
        let maxLen = MemoryLayout.size(ofValue: addr.sun_path)
        guard pathBytes.count <= maxLen else { return nil }

        withUnsafeMutablePointer(to: &addr.sun_path.0) { ptr in
            for i in 0..<pathBytes.count {
                ptr[i] = pathBytes[i]
            }
        }

        let connectRes = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                Darwin.connect(fd, sockPtr, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard connectRes == 0 else { return nil }

        let reqId = Int.random(in: 100...999999)
        let payload: [String: Any] = ["command": command, "request_id": reqId]
        guard var data = try? JSONSerialization.data(withJSONObject: payload) else { return nil }
        data.append(0x0A)

        let written = data.withUnsafeBytes { rawBuf -> Int in
            guard let base = rawBuf.baseAddress else { return -1 }
            return Darwin.write(fd, base, data.count)
        }
        guard written == data.count else { return nil }

        var buffer = [UInt8](repeating: 0, count: 4096)
        var accumulated = Data()
        for _ in 0..<6 {
            let n = Darwin.read(fd, &buffer, buffer.count)
            if n <= 0 { break }
            accumulated.append(buffer, count: n)
            if let text = String(data: accumulated, encoding: .utf8) {
                for line in text.split(separator: "\n") {
                    if let lineData = line.data(using: .utf8),
                       let obj = try? JSONSerialization.jsonObject(with: lineData) as? [String: Any],
                       let respId = obj["request_id"] as? Int, respId == reqId {
                        return obj
                    }
                }
            }
        }
        return nil
    }

    func getDoubleProperty(_ name: String) -> Double? {
        guard let resp = sendCommand(["get_property", name]) else { return nil }
        if let val = resp["data"] as? Double { return val }
        if let val = resp["data"] as? Int { return Double(val) }
        return nil
    }

    func seek(to seconds: Int) {
        _ = sendCommand(["seek", seconds, "absolute"])
    }

    func setProperty(_ name: String, value: Any) {
        _ = sendCommand(["set_property", name, value])
    }

    @discardableResult
    func loadFile(url: String) -> Bool {
        guard let resp = sendCommand(["loadfile", url, "replace"]) else { return false }
        return (resp["error"] as? String) == "success"
    }

    func quit() {
        _ = sendCommand(["quit"])
    }

    func isAlive() -> Bool {
        guard isSocketPresent else { return false }
        return sendCommand(["get_property", "pid"]) != nil
    }

    var isSocketPresent: Bool {
        FileManager.default.fileExists(atPath: socketPath)
    }
}
