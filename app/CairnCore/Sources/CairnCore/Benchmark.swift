import Darwin
import Foundation
import FoundationModels
import UIKit

/// One line in a benchmark export.
public struct BenchmarkSample: Identifiable, Sendable, Codable {
    public let id: UUID
    public let promptName: String
    public let backend: String
    public let timeToFirstTokenMs: Double
    public let tokensPerSecond: Double
    public let peakMemoryMB: Double
    public let thermalStateStart: String
    public let thermalStateEnd: String
    public let batteryLevelDelta: Float
    public let timestamp: Date

    public init(
        id: UUID = UUID(),
        promptName: String,
        backend: String,
        timeToFirstTokenMs: Double,
        tokensPerSecond: Double,
        peakMemoryMB: Double,
        thermalStateStart: String,
        thermalStateEnd: String,
        batteryLevelDelta: Float,
        timestamp: Date = Date()
    ) {
        self.id = id
        self.promptName = promptName
        self.backend = backend
        self.timeToFirstTokenMs = timeToFirstTokenMs
        self.tokensPerSecond = tokensPerSecond
        self.peakMemoryMB = peakMemoryMB
        self.thermalStateStart = thermalStateStart
        self.thermalStateEnd = thermalStateEnd
        self.batteryLevelDelta = batteryLevelDelta
        self.timestamp = timestamp
    }
}

/// Fixed prompts for repeatable runs ([#14](https://github.com/anhvule/cairn/issues/14)).
public enum BenchmarkSuite {
    public static let prompts: [(name: String, text: String)] = [
        ("short-summary", "Summarize this note in one sentence:\n\nBuy oat milk and call Sam about hiring."),
        ("medium-summary", "Summarize this note:\n\n" + String(repeating: "We discussed the roadmap and budgets. ", count: 40)),
        ("question", "What groceries did I note this week?"),
    ]

    public static func csv(_ samples: [BenchmarkSample]) -> String {
        var lines = [
            "timestamp,prompt,backend,ttft_ms,tokens_per_s,peak_memory_mb,thermal_start,thermal_end,battery_delta",
        ]
        let formatter = ISO8601DateFormatter()
        for sample in samples {
            lines.append(
                [
                    formatter.string(from: sample.timestamp),
                    sample.promptName,
                    sample.backend,
                    String(format: "%.2f", sample.timeToFirstTokenMs),
                    String(format: "%.2f", sample.tokensPerSecond),
                    String(format: "%.2f", sample.peakMemoryMB),
                    sample.thermalStateStart,
                    sample.thermalStateEnd,
                    String(format: "%.3f", sample.batteryLevelDelta),
                ].joined(separator: ",")
            )
        }
        return lines.joined(separator: "\n")
    }
}

@MainActor
public enum BenchmarkRunner {
    public static func run(
        engine: CairnEngine,
        sustained: Bool = false
    ) async throws -> [BenchmarkSample] {
        engine.refreshAvailability()
        guard engine.availability == .available else { return [] }
        var results: [BenchmarkSample] = []
        let backend = LanguageModelBackend.stored.rawValue
        let prompts = sustained
            ? Array(repeating: BenchmarkSuite.prompts, count: 6).flatMap { $0 }
            : BenchmarkSuite.prompts
        for (name, text) in prompts {
            results.append(try await measure(name: name, text: text, backend: backend, engine: engine))
            try await Task.sleep(for: .milliseconds(200))
        }
        return results
    }

    private static func measure(
        name: String,
        text: String,
        backend: String,
        engine: CairnEngine
    ) async throws -> BenchmarkSample {
        let thermalStart = ProcessInfo.processInfo.thermalState.label
        let batteryStart = UIDevice.current.batteryLevel
        UIDevice.current.isBatteryMonitoringEnabled = true
        let started = ContinuousClock.now
        let signpost = ModelSignpost.begin("BenchmarkSummary")
        let memoryStart = currentMemoryMB()
        var firstToken: ContinuousClock.Instant?
        var tokenCount = 0
        var lastTokenTime = started
        let note = Note(id: UUID(), text: text, createdAt: Date())
        for try await chunk in engine.summary(of: note) {
            if firstToken == nil { firstToken = .now }
            tokenCount += max(1, chunk.split(whereSeparator: \.isWhitespace).count)
            lastTokenTime = .now
        }
        ModelSignpost.end("BenchmarkSummary", id: signpost)
        let memoryEnd = currentMemoryMB()
        let ttftMs = firstToken.map { ms in
            Double(started.duration(to: ms).components.seconds) * 1000
                + Double(started.duration(to: ms).components.attoseconds) / 1_000_000_000_000_000
        } ?? 0
        let duration = firstToken.map {
            Double($0.duration(to: lastTokenTime).components.seconds)
                + Double($0.duration(to: lastTokenTime).components.attoseconds) / 1_000_000_000_000_000
        } ?? 1
        let tps = duration > 0 ? Double(tokenCount) / duration : 0
        return BenchmarkSample(
            promptName: name,
            backend: backend,
            timeToFirstTokenMs: ttftMs,
            tokensPerSecond: tps,
            peakMemoryMB: max(memoryStart, memoryEnd),
            thermalStateStart: thermalStart,
            thermalStateEnd: ProcessInfo.processInfo.thermalState.label,
            batteryLevelDelta: UIDevice.current.batteryLevel - batteryStart
        )
    }

    private static func currentMemoryMB() -> Double {
        var info = mach_task_basic_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info_data_t>.size) / 4
        let kerr = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
            }
        }
        guard kerr == KERN_SUCCESS else { return 0 }
        return Double(info.resident_size) / 1_048_576
    }
}

extension ProcessInfo.ThermalState {
    var label: String {
        switch self {
        case .nominal: "nominal"
        case .fair: "fair"
        case .serious: "serious"
        case .critical: "critical"
        @unknown default: "unknown"
        }
    }
}