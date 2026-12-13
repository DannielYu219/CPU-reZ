import Foundation
import Darwin
import ServiceManagement

struct PowerMetricsReading {
    let coreFrequenciesMHz: [Int: Int]
    let gpuFrequencyMHz: Int?
    let sampledAt: Date

    private static let corePattern = try! NSRegularExpression(pattern: #"(?im)^[ \t]*CPU\s+(\d+)\s+frequency:\s*(\d+)\s*MHz\b"#)
    private static let gpuPattern = try! NSRegularExpression(pattern: #"(?im)^[ \t]*GPU\s+HW\s+active\s+frequency:\s*(\d+)\s*MHz\b"#)

    static func parse(_ text: String, sampledAt: Date = Date()) -> PowerMetricsReading? {
        let range = NSRange(text.startIndex..., in: text)
        var cores: [Int: Int] = [:]
        for match in corePattern.matches(in: text, range: range) where match.numberOfRanges == 3 {
            guard let idRange = Range(match.range(at: 1), in: text),
                  let valueRange = Range(match.range(at: 2), in: text),
                  let id = Int(text[idRange]), let value = Int(text[valueRange]) else { continue }
            cores[id] = value
        }
        let gpu = gpuPattern.firstMatch(in: text, range: range)
            .flatMap { Range($0.range(at: 1), in: text) }
            .flatMap { Int(text[$0]) }
        guard !cores.isEmpty || gpu != nil else { return nil }
        return PowerMetricsReading(coreFrequenciesMHz: cores, gpuFrequencyMHz: gpu, sampledAt: sampledAt)
    }
}

/// The helper emits one line at a time. A GPU line must never renew a CPU sample.
struct FrequencyCache {
    private var cores: [Int: (mhz: Int, time: Date)] = [:]
    private var gpu: (mhz: Int, time: Date)?

    mutating func insert(_ sample: PowerMetricsReading) {
        for (id, mhz) in sample.coreFrequenciesMHz { cores[id] = (mhz, sample.sampledAt) }
        if let mhz = sample.gpuFrequencyMHz { gpu = (mhz, sample.sampledAt) }
    }

    func snapshot(at now: Date = Date()) -> PowerMetricsReading? {
        func fresh(_ time: Date) -> Bool { (0...4).contains(now.timeIntervalSince(time)) }
        let cpu = cores.filter { fresh($0.value.time) }
        let graphics = gpu.flatMap { fresh($0.time) ? $0 : nil }
        guard let latest = (cpu.values.map(\.time) + [graphics?.time].compactMap { $0 }).max() else { return nil }
        return PowerMetricsReading(coreFrequenciesMHz: cpu.mapValues(\.mhz),
                                   gpuFrequencyMHz: graphics?.mhz, sampledAt: latest)
    }
}

enum PowerMetricsSampler {
    static let daemonPlist = "local.cpu-rez.mac.admin.plist"

    static func registerHelper() throws -> Bool {
        let service = SMAppService.daemon(plistName: daemonPlist)
        if service.status == .enabled {
            return true
        }
        if service.status == .requiresApproval {
            SMAppService.openSystemSettingsLoginItems()
            return false
        }
        try service.register()
        guard service.status == .enabled else {
            SMAppService.openSystemSettingsLoginItems()
            return false
        }
        return true
    }

    static func stream(onReading: (PowerMetricsReading) -> Void) throws {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw PowerMetricsError.helperUnavailable }
        defer { close(fd) }
        var noSignal: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &noSignal, socklen_t(MemoryLayout.size(ofValue: noSignal)))
        var timeout = timeval(tv_sec: 5, tv_usec: 0)
        let size = socklen_t(MemoryLayout.size(ofValue: timeout))
        guard setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, size) == 0,
              setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &timeout, size) == 0 else {
            throw PowerMetricsError.helperUnavailable
        }
        var address = sockaddr_un(); address.sun_family = sa_family_t(AF_UNIX)
        let path = "/var/run/local.cpu-rez.mac.admin.sock"
        let connected = path.withCString { pathPointer in
            strlcpy(&address.sun_path.0, pathPointer, MemoryLayout.size(ofValue: address.sun_path))
            return withUnsafePointer(to: &address) { pointer in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
                }
            }
        }
        guard connected == 0 else { throw PowerMetricsError.helperUnavailable }
        let request = Array("stream\n".utf8)
        let sent = request.withUnsafeBytes { Darwin.write(fd, $0.baseAddress, $0.count) }
        guard sent == request.count else { throw PowerMetricsError.helperUnavailable }

        try readStream(fd, onReading: onReading)
    }

    static func readStream(_ fd: Int32, onReading: (PowerMetricsReading) -> Void) throws {
        var pending = Data()
        var buffer = [UInt8](repeating: 0, count: 2048)
        var lastReading = DispatchTime.now()
        while true {
            let count = recv(fd, &buffer, buffer.count, 0)
            if count < 0 && errno == EINTR { continue }
            if count < 0 && (errno == EAGAIN || errno == EWOULDBLOCK) { throw PowerMetricsError.noFrequencyData }
            if count == 0 { throw PowerMetricsError.commandFailed("频率连接已断开") }
            guard count > 0 else { throw PowerMetricsError.helperUnavailable }
            pending.append(contentsOf: buffer[..<count])
            while let newline = pending.firstIndex(of: 10) {
                let lineData = pending.prefix(upTo: newline)
                pending.removeSubrange(...newline)
                let line = String(decoding: lineData, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                if let reading = PowerMetricsReading.parse(line) {
                    lastReading = .now()
                    onReading(reading)
                } else if line.hasPrefix("ERROR ") {
                    throw PowerMetricsError.commandFailed(String(line.dropFirst(6)))
                }
            }
            guard pending.count < 8192, DispatchTime.now() < lastReading + .seconds(5) else {
                throw PowerMetricsError.noFrequencyData
            }
        }
    }
}

enum PowerMetricsError: LocalizedError {
    case helperUnavailable
    case commandFailed(String)
    case noFrequencyData

    var errorDescription: String? {
        switch self {
        case .helperUnavailable: return "管理员助手未运行或尚未获准"
        case .commandFailed(let message): return message.isEmpty ? "频率采样失败" : message
        case .noFrequencyData: return "系统没有返回频率数据"
        }
    }
}
