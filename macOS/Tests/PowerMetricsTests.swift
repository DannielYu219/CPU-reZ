import Foundation

@main struct PowerMetricsTests {
    static func main() {
        let timestamp = Date(timeIntervalSince1970: 1_700_000_000)
        let sample = """
          CPU 0 frequency: 600 MHz
        CPU 1   frequency: 2400 MHz
        GPU HW active frequency: 1398 MHz
        """
        let reading = PowerMetricsReading.parse(sample, sampledAt: timestamp)
        precondition(reading?.coreFrequenciesMHz == [0: 600, 1: 2400])
        precondition(reading?.gpuFrequencyMHz == 1398)
        precondition(reading?.sampledAt == timestamp)

        let cpuOnly = PowerMetricsReading.parse("CPU 11 frequency: 1200 MHz\n")
        precondition(cpuOnly?.coreFrequenciesMHz == [11: 1200])
        precondition(cpuOnly?.gpuFrequencyMHz == nil)
        precondition(PowerMetricsReading.parse("no frequency data\n") == nil)
        var cache = FrequencyCache()
        cache.insert(reading!)
        cache.insert(PowerMetricsReading.parse("CPU 0 frequency: 0 MHz", sampledAt: timestamp.addingTimeInterval(3))!)
        let later = cache.snapshot(at: timestamp.addingTimeInterval(5))
        precondition(later?.coreFrequenciesMHz == [0: 0] && later?.gpuFrequencyMHz == nil)
        cache.insert(PowerMetricsReading.parse("GPU HW active frequency: 340 MHz", sampledAt: timestamp.addingTimeInterval(6))!)
        precondition(cache.snapshot(at: timestamp.addingTimeInterval(8))?.coreFrequenciesMHz.isEmpty == true)
        precondition(cache.snapshot(at: timestamp.addingTimeInterval(11)) == nil)
        precondition(cache.snapshot(at: timestamp.addingTimeInterval(-1)) == nil)
        testStream()
        print("PowerMetrics parser tests passed")
    }

    static func testStream() {
        var fds = [Int32](repeating: -1, count: 2)
        precondition(socketpair(AF_UNIX, SOCK_STREAM, 0, &fds) == 0)
        defer { close(fds[0]); close(fds[1]) }
        let message = String(repeating: "\n", count: 2040) + "CPU 3 frequency: 2100 MHz\nGPU HW active frequency: 800 MHz\n"
        let sent = Array(message.utf8).withUnsafeBytes { write(fds[0], $0.baseAddress, $0.count) }
        precondition(sent == message.utf8.count)
        shutdown(fds[0], SHUT_WR)
        var records: [PowerMetricsReading] = []
        do {
            try PowerMetricsSampler.readStream(fds[1]) { records.append($0) }
            preconditionFailure("unexpected clean stream termination")
        } catch PowerMetricsError.commandFailed {
            precondition(records.count == 2 && records[0].coreFrequenciesMHz[3] == 2100 && records[1].gpuFrequencyMHz == 800)
        } catch { preconditionFailure(error.localizedDescription) }
    }
}
