import CairnCore
import Foundation
import Testing
import os

/// The benchmark runner and its export, with the scripted fake.
@MainActor
@Suite("Benchmark")
struct BenchmarkTests {
    private func runner(
        _ model: ScriptedModel,
        availability: ModelAvailability = .available,
        conditions: @escaping @MainActor () -> DeviceConditions = { DeviceConditions() }
    ) -> BenchmarkRunner {
        BenchmarkRunner(
            backend: "scripted", model: model, availability: { availability }, conditions: conditions)
    }

    private func collect(_ stream: AsyncThrowingStream<BenchmarkSample, any Error>) async throws -> [BenchmarkSample] {
        var samples: [BenchmarkSample] = []
        for try await sample in stream { samples.append(sample) }
        return samples
    }

    @Test("Every prompt runs once per pass, labelled with the backend")
    func passes() async throws {
        let samples = try await collect(runner(ScriptedModel(.text(["Fine."]))).run(.passes(2)))

        let names = BenchmarkSuite.prompts.map(\.name)
        #expect(samples.map(\.prompt) == names + names)
        #expect(samples.map(\.pass) == names.map { _ in 1 } + names.map { _ in 2 })
        #expect(samples.allSatisfy { $0.backend == "scripted" })
        #expect(samples.map(\.elapsedSeconds) == samples.map(\.elapsedSeconds).sorted())
    }

    // Each fragment is one token of three words. Counting words, or adding up
    // the cumulative snapshots, would give far more.
    @Test("Tokens are the model's own count, not words in the stream", .timeLimit(.minutes(1)))
    func countsTokens() async throws {
        let fragments = Array(repeating: "one two three ", count: 80)
        let model = ScriptedModel(.text(fragments), beforeFragment: {
            try? await Task.sleep(for: .milliseconds(5))
        })
        let samples = try await collect(runner(model).run(.passes(1)))

        for sample in samples {
            #expect(sample.outputTokens == 80)
            let first = try #require(sample.timeToFirstTextMs)
            #expect(first > 0 && first <= sample.totalMs)
            // At least 5 ms a token, so never above 200 a second.
            if let speed = sample.tokensPerSecond { #expect(speed > 0 && speed <= 210) }
        }
    }

    // The system model hands over about ten tokens at a time, so a short reply
    // lands in one or two bursts and the gap between them says nothing.
    @Test("A reply too short to time has no speed")
    func shortReply() async throws {
        let model = ScriptedModel(.text(Array(repeating: "word ", count: 20)), beforeFragment: {
            try? await Task.sleep(for: .milliseconds(2))
        })
        let samples = try await collect(runner(model).run(.passes(1)))

        #expect(samples.allSatisfy { $0.outputTokens == 20 && $0.tokensPerSecond == nil })
    }

    @Test("Peak memory catches a spike that is gone by the end", .timeLimit(.minutes(1)))
    func peakMemory() async throws {
        let calm = try await collect(runner(ScriptedModel(.text(["Fine."]))).run(.passes(1)))
        let spiky = ScriptedModel(.text(["Fine."]), beforeFragment: {
            let size = 200 * 1_048_576
            let block = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: 16_384)
            memset(block, 1, size)
            try? await Task.sleep(for: .milliseconds(150))
            block.deallocate()
        })
        let samples = try await collect(runner(spiky).run(.passes(1)))

        let base = try #require(calm.map(\.peakAppMemoryMB).max())
        #expect(base > 0)
        #expect(samples.allSatisfy { $0.peakAppMemoryMB > base + 100 })
    }

    @Test("Heat and battery are read before and after each prompt")
    func conditions() async throws {
        var level = 0.80
        let samples = try await collect(runner(ScriptedModel(.text(["Fine."])), conditions: {
            defer { level -= 0.01 }
            return DeviceConditions(
                thermalState: level > 0.795 ? "nominal" : "fair",
                batteryLevel: level, batteryState: "unplugged")
        }).run(.passes(1)))

        let first = try #require(samples.first)
        #expect(first.thermalStart == "nominal")
        #expect(first.thermalEnd == "fair")
        #expect(abs(try #require(first.batteryStart) - 0.80) < 0.001)
        #expect(abs(try #require(first.batteryEnd) - 0.79) < 0.001)
        #expect(first.batteryState == "unplugged")
    }

    @Test("A sustained run repeats the suite until its time is up", .timeLimit(.minutes(1)))
    func sustained() async throws {
        let model = ScriptedModel(.text(["Fine."]), beforeFragment: {
            try? await Task.sleep(for: .milliseconds(50))
        })
        let samples = try await collect(runner(model).run(.sustained(.seconds(1))))

        #expect(samples.count > BenchmarkSuite.prompts.count)
        #expect(samples.allSatisfy { $0.elapsedSeconds < 1 })
        #expect(try #require(samples.last).elapsedSeconds > 0.5)
    }

    @Test("An unavailable model is an error that says why, not an empty result")
    func unavailable() async throws {
        let stream = runner(ScriptedModel(.text(["Fine."])), availability: .appleIntelligenceOff).run(.passes(1))
        await #expect(throws: SummaryError.unavailable(.appleIntelligenceOff)) {
            for try await _ in stream {}
        }
    }

    @Test("A model error reaches the caller")
    func modelError() async throws {
        let stream = runner(ScriptedModel(.failure(Failure.rateLimited.error))).run(.passes(1))
        await #expect(throws: SummaryError.busy) {
            for try await _ in stream {}
        }
    }

    @Test("The trend compares each prompt's first and last minute")
    func trend() {
        let speeds: [(Double, Double)] = [(0, 30), (20, 32), (40, 34), (100, 5), (250, 20), (290, 24)]
        let samples = speeds.map {
            BenchmarkSample(backend: "scripted", prompt: "long-answer", elapsedSeconds: $0.0, tokensPerSecond: $0.1)
        }
        let trends = BenchmarkTrend.trends(in: samples)

        #expect(trends.map(\.prompt) == ["long-answer"])
        #expect(trends.first?.early == 32)
        #expect(trends.first?.late == 22)
        #expect(abs((trends.first?.change ?? 0) + 0.3125) < 0.0001)
        // Under two minutes there is no separate first and last minute.
        #expect(BenchmarkTrend.trends(in: Array(samples.prefix(4))).isEmpty)
    }

    @Test("The export has a field for every column and leaves unmeasured ones empty")
    func csv() throws {
        let environment = BenchmarkEnvironment(device: "iPhone16,2", os: "iOS 27.3", build: "Release")
        let measured = BenchmarkSample(
            backend: "system", prompt: "short-summary", elapsedSeconds: 12.34,
            timeToFirstTextMs: 120, outputTokens: 40, tokensPerSecond: 31.5,
            thermalStart: "nominal", thermalEnd: "fair",
            batteryStart: 0.8, batteryEnd: 0.79, batteryState: "unplugged")
        let unmeasured = BenchmarkSample(backend: "system", prompt: "question")
        let lines = BenchmarkSuite.csv([measured, unmeasured], environment: environment)
            .split(separator: "\n").map(String.init)

        try #require(lines.count == 3)
        let columns = lines[0].components(separatedBy: ",")
        // The device name holds a comma, so it is quoted and splits in two here.
        #expect(lines[1].contains("\"iPhone16,2\",iOS 27.3,Release,system,short-summary"))
        #expect(lines[1].components(separatedBy: ",").count == columns.count + 1)
        #expect(lines[1].hasSuffix("nominal,fair,0.80,0.79,unplugged"))
        #expect(lines[2].hasSuffix(",,,,,"))
        #expect(columns.contains("tokens_per_s") && columns.contains("elapsed_s"))
    }
}
