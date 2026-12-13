import Foundation

@main struct RunnerTests {
    static func main() throws {
        let executable = URL(fileURLWithPath: CommandLine.arguments[1])
        precondition(referenceCPUs.count == 50 && referenceCPUs[defaultReference].single == 820)
        precondition(referenceCPUs.prefix(13).allSatisfy { !$0.isX86 && !$0.name.contains("X86") })
        precondition(referenceCPUs.dropFirst(13).allSatisfy {
            $0.name.hasSuffix("（X86 平台）") && $0.single > 0 && $0.multi > 0
        })
        precondition(Set(referenceCPUs.map(\.name)).count == referenceCPUs.count)
        let ryzen = referenceCPUs.first { $0.name.contains("7950X") }
        precondition(ryzen?.single == 767 && ryzen?.multi == 15728)
        let job = BenchmarkRunner(executable: executable)
        var phases: [Int] = []; var liveEvents = 0
        let quickStart = Date()
        let score = try job.run(threads: 1, reference: 11, quick: true) { event in
            if event.kind == "phase" { phases.append(event.pass); precondition(event.durationMS == 250) }
            if event.kind == "progress", let score = event.score, score > 0 {
                liveEvents += 1; precondition(score.rounded(.towardZero) == score)
                precondition(Date().timeIntervalSince(quickStart) < 3)
            }
        }
        precondition(Date().timeIntervalSince(quickStart) >= 0.25 && phases == [1] && liveEvents >= 2)
        precondition(score.headline > 0 && score.threads == 1)
        // A selected count of one still has two distinct, correctly ordered phases.
        for count in [1, 2] {
            var order: [String] = []; var results: [String] = []; var samples: [String: Int] = [:]
            let start = Date()
            let ref = count == 1 ? 13 : 49
            let pair = try BenchmarkRunner(executable: executable).benchmark(threads: count, reference: ref, quick: true) { event in
                precondition(event.test == "multi" || event.test == "single")
                precondition(event.threads == (event.test == "multi" ? count : 1))
                if event.kind == "phase" { order.append(event.test); precondition(event.durationMS == 250) }
                if event.kind == "warmup" { fatalError("Normal benchmark must not warm up") }
                if event.kind == "result" { results.append(event.test); precondition(event.elapsedMS >= 250) }
                if event.kind == "progress", let value = event.score, value > 0 {
                    samples[event.test, default: 0] += 1
                    if event.test == "single" { precondition(value.rounded(.towardZero) == value) }
                }
            }
            precondition(order == ["multi", "single"] && results == order)
            precondition(Date().timeIntervalSince(start) >= 0.51)
            precondition(samples["multi", default: 0] >= 2 && samples["single", default: 0] >= 2)
            precondition(pair.multi.threads == count && pair.single.threads == 1)
            precondition(pair.multi.output.contains("test=multi") && !pair.multi.output.contains("test=single"))
            precondition(pair.single.output.contains("test=single") && !pair.single.output.contains("test=multi"))
            // Confirm both ends of the extended table reach the C driver's ratio calculation.
            let (single, multi) = ref == 13 ? (865.0, 18900.0) : (272.0, 530.0)
            for (score, baseline) in [(pair.single, single), (pair.multi, multi)] {
                let part = score.output.components(separatedBy: "vs-ref=").last!.prefix(while: \.isNumber)
                let ratio = Double(part)!
                let expected = score.headline * 100 / baseline
                // Driver truncates to an integer before printing the four-decimal score.
                precondition(ratio - 0.001 <= expected && expected < ratio + 1.001)
            }
        }
        let fractional = try BenchScore.parse("backend=\(BenchmarkBackend.code) N=1 raw=5.001 headline=1280.25 vs-ref=100%", expectedThreads: 1)
        precondition(fractional.headline == 1280.25 && fractional.displayText.contains("1280.2"))
        let invalid = ["", "backend=0 N=1 raw=5.0 headline=1200 vs-ref=100%", "backend=\(BenchmarkBackend.code) N=2 raw=5.0 headline=1200 vs-ref=100%", "backend=\(BenchmarkBackend.code) N=1 raw=5.0 headline=0 vs-ref=0%"]
        for value in invalid {
            do { _ = try BenchScore.parse(value, expectedThreads: 1); fatalError("Accepted invalid output") }
            catch BenchError.failed(_) { }
        }
        precondition(BenchEvent.parse("event=progress test=multi score=nan") == nil)
        let missing = BenchmarkRunner(executable: URL(fileURLWithPath: "/not/a/real/benchmark"))
        do { _ = try missing.run(threads: 1, reference: 11); fatalError("Accepted missing binary") }
        catch BenchError.failed(_) { }
        let cancelled = BenchmarkRunner(executable: executable); cancelled.cancel()
        do { _ = try cancelled.run(threads: 1, reference: 11); fatalError("Ignored cancellation") }
        catch BenchError.cancelled { }
        let active = BenchmarkRunner(executable: executable)
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.03) { active.cancel() }
        let start = Date()
        do { _ = try active.benchmark(threads: 2, reference: 11); fatalError("Failed to cancel running process") }
        catch BenchError.cancelled { }
        precondition(Date().timeIntervalSince(start) < 3)
        let transition = BenchmarkRunner(executable: executable)
        do {
            _ = try transition.benchmark(threads: 2, reference: 11, quick: true) { event in
                if event.kind == "result", event.test == "multi" { transition.cancel() }
            }
            fatalError("Saved a partial benchmark")
        } catch BenchError.cancelled { }
        let stress = BenchmarkRunner(executable: executable)
        var cycles = 0
        let stressStart = Date()
        do {
            try stress.stress(threads: 2, reference: 11) { event in
                if event.kind == "phase" { precondition(event.durationMS == 4000) }
                if event.kind == "stress" {
                    cycles += 1
                    precondition(event.cycle == cycles && event.elapsedMS >= 4000 && event.work > 0)
                    if cycles == 2 { stress.cancel() }
                }
            }
            fatalError("Stress returned a normal score")
        } catch BenchError.cancelled { }
        precondition(cycles == 2 && Date().timeIntervalSince(stressStart) < 30)
        print("Runner passed: multi/single sequencing at 1T and 2T, live callbacks, fractional scores, cancellation in phase and transition, two persistent 4s stress cycles")
    }
}
