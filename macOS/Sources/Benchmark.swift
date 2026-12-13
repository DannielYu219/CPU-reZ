import Foundation

enum BenchmarkBackend {
    #if arch(arm64)
    static let name = "NEON"
    static let option = "--neon"
    static let code = 1
    #else
    static let name = "Scalar · x86_64"
    static let option = "--scalar"
    static let code = 3
    #endif
}

struct ReferenceCPU {
    let name: String
    let single: Double
    let multi: Double
    let isX86: Bool
    var note: String {
        let source = isX86 ? "Windows CPU-Z 3.02.1 · 17.01.SSE" : "CPU-reZ · WoA 参考表"
        return "\(source) · 单线程 \(Int(single)) · 多线程 \(Int(multi))"
    }
}

let woaReferenceCount = Int(REZ_WOA_COUNT)
let referenceCPUs: [ReferenceCPU] = (0..<Int(rez_reference_count())).map { i in
    let row = rez_reference(Int32(i))
    let isX86 = i >= woaReferenceCount
    let title = String(cString: row.name) + (isX86 ? "（X86 平台）" : "")
    return ReferenceCPU(name: title, single: Double(row.single_ref), multi: Double(row.multi_ref), isX86: isX86)
}
let defaultReference = Int(rez_default_reference())

struct BenchScore {
    let headline: Double
    let threads: Int
    let output: String
    var displayText: String {
        var lines: [String] = []
        for line in output.split(separator: "\n") where line.hasPrefix("pass") {
            let parts = line.split(separator: " ")
            if let duration = parts.first(where: { $0.hasPrefix("ns=") }),
               let ns = Double(duration.dropFirst(3)) {
                lines.append(String(format: "阶段 %d 完成 · 测量 %.2f 秒", lines.count + 1, ns / 1_000_000_000))
            }
        }
        lines.append(String(format: "得分：%.1f · %d 线程", headline, threads))
        return lines.joined(separator: "\n") + "\n"
    }
    static func parse(_ output: String, expectedThreads: Int, test: String? = nil) throws -> BenchScore {
        let output = test.map { test in output.split(separator: "\n").filter {
            $0.split(separator: " ").contains(Substring("test=" + test))
        }.joined(separator: "\n") + "\n" } ?? output
        let regex = try NSRegularExpression(pattern: #"(?m)^backend=\#(BenchmarkBackend.code) N=(\d+) raw=([0-9.]+) headline=([0-9.]+) vs-ref=\d+%"#)
        guard let match = regex.firstMatch(in: output, range: NSRange(output.startIndex..., in: output)),
            let threadRange = Range(match.range(at: 1), in: output),
            let scoreRange = Range(match.range(at: 3), in: output),
            let rawRange = Range(match.range(at: 2), in: output),
            let raw = Double(output[rawRange]), raw.isFinite, raw > 0,
            let threads = Int(output[threadRange]), threads == expectedThreads,
            let score = Double(output[scoreRange]), score.isFinite, score > 0 else {
            throw BenchError.failed("跑分输出不完整，未保存成绩。\n" + output)
        }
        return BenchScore(headline: score, threads: threads, output: output)
    }
}
enum BenchError: LocalizedError {
    case cancelled
    case failed(String)
    var errorDescription: String? {
        switch self { case .cancelled: return "测试已停止"; case .failed(let s): return s }
    }
}
struct BenchEvent {
    let kind: String
    let test: String
    let threads: Int
    let score: Double?
    let pass: Int
    let cycle: Int
    let elapsedMS: Int
    let durationMS: Int
    let work: Int
    static func parse(_ line: String) -> BenchEvent? {
        var fields: [String: String] = [:]
        for item in line.split(separator: " ") {
            let pair = item.split(separator: "=", maxSplits: 1)
            if pair.count == 2 { fields[String(pair[0])] = String(pair[1]) }
        }
        guard let kind = fields["event"], ["warmup", "phase", "progress", "stress", "result"].contains(kind) else { return nil }
        let score = fields["score"].flatMap(Double.init)
        if fields["score"] != nil && score == nil { return nil }
        if let score, !score.isFinite || score < 0 { return nil }
        return BenchEvent(kind: kind, test: fields["test"] ?? "", threads: Int(fields["threads"] ?? "") ?? 0,
            score: score, pass: Int(fields["pass"] ?? "") ?? 0,
            cycle: Int(fields["cycle"] ?? "") ?? 0, elapsedMS: Int(fields["elapsed_ms"] ?? "") ?? ((Int(fields["ns"] ?? "") ?? 0) / 1_000_000),
            durationMS: Int(fields["duration_ms"] ?? "") ?? 0, work: Int(fields["work"] ?? "") ?? 0)
    }
}
final class BenchmarkRunner {
    private let lock = NSLock()
    private var process: Process?
    private var cancelled = false
    let executable: URL
    init(executable: URL) { self.executable = executable }
    func cancel() {
        lock.lock(); cancelled = true
        if let p = process, p.isRunning { p.terminate() }
        lock.unlock()
    }
    var isCancelled: Bool {
        lock.lock(); defer { lock.unlock() }; return cancelled
    }
    func run(threads: Int, reference: Int, quick: Bool = false,
             onEvent: ((BenchEvent) -> Void)? = nil) throws -> BenchScore {
        let output = try execute(threads: threads, reference: reference,
            options: quick ? ["--quick"] : [], continuous: false, onEvent: onEvent)
        return try BenchScore.parse(output, expectedThreads: threads)
    }
    func benchmark(threads: Int, reference: Int, quick: Bool = false,
                   onEvent: ((BenchEvent) -> Void)? = nil) throws -> (single: BenchScore, multi: BenchScore) {
        let output = try execute(threads: threads, reference: reference,
            options: ["--sequence"] + (quick ? ["--quick"] : []), continuous: false, onEvent: onEvent)
        return (try BenchScore.parse(output, expectedThreads: 1, test: "single"),
                try BenchScore.parse(output, expectedThreads: threads, test: "multi"))
    }
    func stress(threads: Int, reference: Int, onEvent: @escaping (BenchEvent) -> Void) throws {
        _ = try execute(threads: threads, reference: reference, options: ["--stress"],
                        continuous: true, onEvent: onEvent)
        throw BenchError.failed("压力测试意外结束")
    }
    private func execute(threads: Int, reference: Int, options: [String], continuous: Bool,
                         onEvent: ((BenchEvent) -> Void)?) throws -> String {
        guard (1...1024).contains(threads), referenceCPUs.indices.contains(reference) else {
            throw BenchError.failed("无效的线程数或参考处理器")
        }
        guard FileManager.default.isExecutableFile(atPath: executable.path) else {
            throw BenchError.failed("应用内的跑分程序缺失，请重新构建。")
        }
        let p = Process(); let pipe = Pipe()
        p.executableURL = executable
        p.arguments = [String(threads), String(reference), BenchmarkBackend.option] + options
        p.standardOutput = pipe; p.standardError = pipe
        lock.lock()
        if cancelled { lock.unlock(); throw BenchError.cancelled }
        do { try p.run(); process = p; lock.unlock() }
        catch { lock.unlock(); throw BenchError.failed(error.localizedDescription) }
        let deadline = DispatchWorkItem { [weak self, weak p] in
            guard let self, let p else { return }
            self.lock.lock(); defer { self.lock.unlock() }
            if self.process === p, p.isRunning { p.terminate() }
        }
        if !continuous { DispatchQueue.global().asyncAfter(deadline: .now() + 60, execute: deadline) }
        var pending = Data(); var output = ""
        func receive(_ data: Data) {
            pending.append(data)
            while let newline = pending.firstIndex(of: 10) {
                let line = String(decoding: pending[..<newline], as: UTF8.self)
                pending.removeSubrange(...newline)
                output += line + "\n"
                if continuous && output.count > 32_000 { output = String(output.suffix(16_000)) }
                if let event = BenchEvent.parse(line) { onEvent?(event) }
            }
        }
        while true {
            let data = pipe.fileHandleForReading.availableData
            if data.isEmpty { break }
            receive(data)
        }
        if !pending.isEmpty { receive(Data([10])) }
        p.waitUntilExit(); deadline.cancel()
        lock.lock(); process = nil; let stopped = cancelled; lock.unlock()
        if stopped { throw BenchError.cancelled }
        guard p.terminationStatus == 0 else {
            throw BenchError.failed("跑分程序退出（\(p.terminationStatus)），可能被中断或超过 60 秒。\n" + output)
        }
        return output
    }
}
