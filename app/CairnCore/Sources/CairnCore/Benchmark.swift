import Darwin
import Foundation
import FoundationModels
import UIKit
import os

/// One measured prompt: a line in a benchmark export.
///
/// A value that couldn't be measured is `nil` and exports as an empty field.
public struct BenchmarkSample: Identifiable, Sendable {
    public let id = UUID()
    public var timestamp: Date
    public var backend: String
    public var prompt: String
    /// Which round of the suite this belongs to, from 1. Round 1 includes any cold start.
    public var pass: Int
    /// Seconds from the start of the run to the start of this prompt.
    public var elapsedSeconds: Double
    /// Until the first text arrived. The framework may deliver several tokens
    /// at once, so this covers `firstTextTokens` tokens, not always one.
    public var timeToFirstTextMs: Double?
    public var firstTextTokens: Int
    /// The framework's own counts, not an estimate from the text.
    public var inputTokens: Int
    public var cachedInputTokens: Int
    /// Everything the model generated, including `reasoningTokens`.
    public var outputTokens: Int
    /// The part of `outputTokens` spent thinking, which is not in the reply.
    public var reasoningTokens: Int
    /// Tokens after the first text, over the time they took. `nil` for a reply
    /// too short to time.
    public var tokensPerSecond: Double?
    public var totalMs: Double
    /// Highest `phys_footprint` of this app while the prompt ran. The system
    /// model runs in another process, so its memory is not in here.
    public var peakAppMemoryMB: Double
    public var thermalStart: String?
    public var thermalEnd: String?
    /// 0 to 1.
    public var batteryStart: Double?
    public var batteryEnd: Double?
    public var batteryState: String?

    public init(
        timestamp: Date = Date(),
        backend: String,
        prompt: String,
        pass: Int = 1,
        elapsedSeconds: Double = 0,
        timeToFirstTextMs: Double? = nil,
        firstTextTokens: Int = 0,
        inputTokens: Int = 0,
        cachedInputTokens: Int = 0,
        outputTokens: Int = 0,
        reasoningTokens: Int = 0,
        tokensPerSecond: Double? = nil,
        totalMs: Double = 0,
        peakAppMemoryMB: Double = 0,
        thermalStart: String? = nil,
        thermalEnd: String? = nil,
        batteryStart: Double? = nil,
        batteryEnd: Double? = nil,
        batteryState: String? = nil
    ) {
        self.timestamp = timestamp
        self.backend = backend
        self.prompt = prompt
        self.pass = pass
        self.elapsedSeconds = elapsedSeconds
        self.timeToFirstTextMs = timeToFirstTextMs
        self.firstTextTokens = firstTextTokens
        self.inputTokens = inputTokens
        self.cachedInputTokens = cachedInputTokens
        self.outputTokens = outputTokens
        self.reasoningTokens = reasoningTokens
        self.tokensPerSecond = tokensPerSecond
        self.totalMs = totalMs
        self.peakAppMemoryMB = peakAppMemoryMB
        self.thermalStart = thermalStart
        self.thermalEnd = thermalEnd
        self.batteryStart = batteryStart
        self.batteryEnd = batteryEnd
        self.batteryState = batteryState
    }
}

/// The phone's heat and battery at one moment. `nil` where it can't be read.
public struct DeviceConditions: Sendable {
    public var thermalState: String?
    public var batteryLevel: Double?
    public var batteryState: String?

    public init(thermalState: String? = nil, batteryLevel: Double? = nil, batteryState: String? = nil) {
        self.thermalState = thermalState
        self.batteryLevel = batteryLevel
        self.batteryState = batteryState
    }

    /// Battery monitoring must be on, or the level reads as unknown.
    @MainActor
    public static func current() -> DeviceConditions {
        #if targetEnvironment(simulator)
        // The simulator has no battery and doesn't report the Mac's heat.
        return DeviceConditions()
        #else
        let device = UIDevice.current
        let state: String? = switch device.batteryState {
        case .charging: "charging"
        case .full: "full"
        case .unplugged: "unplugged"
        default: nil
        }
        return DeviceConditions(
            thermalState: ProcessInfo.processInfo.thermalState.label,
            batteryLevel: device.batteryLevel < 0 ? nil : Double(device.batteryLevel),
            batteryState: state)
        #endif
    }
}

/// What a run was made on, so an exported file explains itself.
public struct BenchmarkEnvironment: Sendable {
    public var device: String
    public var os: String
    public var build: String

    public init(device: String, os: String, build: String) {
        self.device = device
        self.os = os
        self.build = build
    }

    public static var current: BenchmarkEnvironment {
        #if targetEnvironment(simulator)
        let model = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] ?? "unknown"
        // On a simulator these name the Mac, whose speed is what gets measured.
        let device = "Simulator (\(model)) on \(sysctl("hw.model") ?? "Mac")"
        #else
        let device = sysctl("hw.machine") ?? "unknown"
        #endif
        let version = ProcessInfo.processInfo.operatingSystemVersion
        #if DEBUG
        let build = "Debug"
        #else
        let build = "Release"
        #endif
        return BenchmarkEnvironment(
            device: device, os: "iOS \(version.majorVersion).\(version.minorVersion)", build: build)
    }

    private static func sysctl(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var bytes = [UInt8](repeating: 0, count: size)
        guard sysctlbyname(name, &bytes, &size, nil, 0) == 0 else { return nil }
        return String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
    }
}

/// Fixed prompts for repeatable runs ([#14](https://github.com/anhvule/cairn/issues/14)).
/// Changing one makes new results incomparable with saved ones.
public enum BenchmarkSuite {
    public static let prompts: [(name: String, text: String)] = [
        ("short-summary", "Summarize this note in one sentence:\n\nBuy oat milk and call Sam about hiring."),
        ("medium-summary", "Summarize this note:\n\n" + String(repeating: "We discussed the roadmap and budgets. ", count: 40)),
        ("question", """
            Answer from these notes only. What groceries did I note this week?

            Monday: buy oat milk and rice. Tuesday: call Sam about hiring. \
            Thursday: we are out of coffee and eggs.
            """),
        // Long enough for a steady generation speed.
        ("long-answer", "Write a packing checklist for a week of hiking, with a reason for each item."),
    ]

    /// A cap, so one prompt can't run away.
    static let maximumResponseTokens = 256

    /// The export: one header line, then one line per sample.
    public static func csv(
        _ samples: [BenchmarkSample],
        environment: BenchmarkEnvironment = .current
    ) -> String {
        let header = [
            "timestamp", "device", "os", "build", "backend", "prompt", "pass", "elapsed_s",
            "first_text_ms", "first_text_tokens", "input_tokens", "cached_input_tokens", "output_tokens",
            "reasoning_tokens", "tokens_per_s", "total_ms", "peak_app_memory_mb", "thermal_start", "thermal_end",
            "battery_start", "battery_end", "battery_state",
        ]
        let formatter = ISO8601DateFormatter()
        func number(_ value: Double?, _ digits: Int) -> String {
            value.map { String(format: "%.\(digits)f", $0) } ?? ""
        }
        let rows = samples.map { sample in
            [
                formatter.string(from: sample.timestamp),
                environment.device, environment.os, environment.build,
                sample.backend, sample.prompt, String(sample.pass), number(sample.elapsedSeconds, 1),
                number(sample.timeToFirstTextMs, 0), String(sample.firstTextTokens),
                String(sample.inputTokens), String(sample.cachedInputTokens), String(sample.outputTokens),
                String(sample.reasoningTokens), number(sample.tokensPerSecond, 2), number(sample.totalMs, 0),
                number(sample.peakAppMemoryMB, 1),
                sample.thermalStart ?? "", sample.thermalEnd ?? "",
                number(sample.batteryStart, 2), number(sample.batteryEnd, 2), sample.batteryState ?? "",
            ]
        }
        return ([header] + rows)
            .map { $0.map(escaped).joined(separator: ",") + "\n" }
            .joined()
    }

    private static func escaped(_ field: String) -> String {
        guard field.contains(where: { ",\"\n".contains($0) }) else { return field }
        return "\"" + field.replacing("\"", with: "\"\"") + "\""
    }
}

/// How one prompt's speed moved between the first and last minute of a run.
public struct BenchmarkTrend: Identifiable, Sendable, Equatable {
    public var id: String { prompt }
    public let prompt: String
    /// Median tokens per second among samples begun in the first and last minute.
    public let early: Double
    public let late: Double
    /// Negative when the run slowed down: -0.2 is 20% slower.
    public var change: Double { late / early - 1 }

    /// One entry per prompt, in suite order. Empty for a run too short to have
    /// a first and a last minute that don't overlap.
    public static func trends(in samples: [BenchmarkSample]) -> [BenchmarkTrend] {
        guard let end = samples.map(\.elapsedSeconds).max(), end >= 120 else { return [] }
        var names: [String] = []
        for sample in samples where !names.contains(sample.prompt) { names.append(sample.prompt) }
        return names.compactMap { name in
            let mine = samples.filter { $0.prompt == name }
            guard let early = median(mine.filter { $0.elapsedSeconds < 60 }.compactMap(\.tokensPerSecond)),
                  let late = median(mine.filter { $0.elapsedSeconds > end - 60 }.compactMap(\.tokensPerSecond)),
                  early > 0
            else { return nil }
            return BenchmarkTrend(prompt: name, early: early, late: late)
        }
    }

    private static func median(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        let middle = sorted.count / 2
        return sorted.count.isMultiple(of: 2) ? (sorted[middle - 1] + sorted[middle]) / 2 : sorted[middle]
    }
}

/// Why a run stopped early. Samples measured before it are still good.
public struct BenchmarkFailure: Error, CustomStringConvertible {
    /// Things that go wrong without the model throwing.
    public enum Problem: Error {
        case noReply
        /// The model didn't say how many tokens it read or wrote.
        case missingUsage
    }

    /// The prompt that failed, or `nil` when none was started.
    public let prompt: String?
    /// What to tell the person.
    public let reason: SummaryError
    /// What actually happened, for a log.
    public let underlying: any Error

    public var description: String {
        "\(prompt.map { "prompt \($0): " } ?? "")\(reason), caused by: \(String(reflecting: underlying))"
    }
}

/// Runs the suite on one backend.
@MainActor
public struct BenchmarkRunner {
    public enum Mode: Sendable, Equatable {
        /// The suite, this many times over.
        case passes(Int)
        /// The suite over and over. No prompt starts after this long.
        case sustained(Duration)
    }

    /// The system model delivers about ten tokens at a time, so the time between
    /// the first and last text means little until several batches have arrived.
    private static let fewestTimedTokens = 50

    private let backend: String
    private let model: any LanguageModel
    private let availability: @MainActor () -> ModelAvailability
    private let conditions: @MainActor () -> DeviceConditions
    private let now: @MainActor () -> ContinuousClock.Instant

    /// - Parameters:
    ///   - backend: the name written beside every result.
    ///   - model: what to measure.
    ///   - availability: whether that model can run. Read once, at the start.
    ///   - conditions: reads heat and battery. Tests inject values.
    ///   - now: the clock that places prompts in the run and ends a sustained
    ///     one. Speeds are always measured in real time.
    public init(
        backend: String,
        model: any LanguageModel,
        availability: @escaping @MainActor () -> ModelAvailability,
        conditions: @escaping @MainActor () -> DeviceConditions = DeviceConditions.current,
        now: @escaping @MainActor () -> ContinuousClock.Instant = { .now }
    ) {
        self.backend = backend
        self.model = model
        self.availability = availability
        self.conditions = conditions
        self.now = now
    }

    /// Streams each sample as it is measured, so a run that fails or is
    /// cancelled keeps what it had. Throws a `BenchmarkFailure`.
    public func run(_ mode: Mode) -> AsyncThrowingStream<BenchmarkSample, any Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                let wasMonitoring = UIDevice.current.isBatteryMonitoringEnabled
                UIDevice.current.isBatteryMonitoringEnabled = true
                defer { UIDevice.current.isBatteryMonitoringEnabled = wasMonitoring }
                var prompt: String?
                do {
                    let state = availability()
                    guard state == .available else { throw SummaryError.unavailable(state) }
                    let start = now()
                    var pass = 1
                    run: while true {
                        if case .passes(let count) = mode, pass > count { break }
                        for (name, text) in BenchmarkSuite.prompts {
                            if case .sustained(let limit) = mode, start.duration(to: now()) >= limit { break run }
                            prompt = name
                            continuation.yield(try await measure(name, text, pass: pass, runStart: start))
                        }
                        pass += 1
                    }
                    continuation.finish()
                } catch {
                    if error is CancellationError || Task.isCancelled {
                        continuation.finish()
                    } else {
                        continuation.finish(throwing: BenchmarkFailure(
                            prompt: prompt, reason: SummaryError(error), underlying: error))
                    }
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private func measure(
        _ name: String, _ text: String, pass: Int, runStart: ContinuousClock.Instant
    ) async throws -> BenchmarkSample {
        let elapsed = runStart.duration(to: now())
        let before = conditions()
        let memory = PeakMemory()
        defer { memory.stop() }
        let timestamp = Date()
        let start = ContinuousClock.now
        var firstText: (at: ContinuousClock.Instant, tokens: Int)?
        var lastToken = start
        var usage: LanguageModelSession.Usage?
        do {
            let signpost = ModelSignpost.begin("Benchmark")
            defer { ModelSignpost.end("Benchmark", id: signpost) }
            // A session per prompt: nothing carries over from the one before.
            let session = LanguageModelSession(model: model)
            // Greedy, so every run of a prompt generates the same reply.
            let options = GenerationOptions(
                samplingMode: .greedy, maximumResponseTokens: BenchmarkSuite.maximumResponseTokens)
            for try await snapshot in session.streamResponse(to: text, options: options) {
                let now = ContinuousClock.now
                let tokens = snapshot.usage.output.totalTokenCount
                if firstText == nil, !snapshot.content.isEmpty { firstText = (now, tokens) }
                // Later snapshots can repeat the reply or only add to the usage.
                if tokens > usage?.output.totalTokenCount ?? 0 { lastToken = now }
                usage = snapshot.usage
            }
        }
        let end = ContinuousClock.now
        try Task.checkCancellation()
        guard let firstText, let usage else { throw BenchmarkFailure.Problem.noReply }
        // Every prompt and reply has tokens, so a zero is a count nobody made.
        guard usage.input.totalTokenCount > 0, usage.output.totalTokenCount > 0 else {
            throw BenchmarkFailure.Problem.missingUsage
        }
        let after = conditions()

        let laterTokens = usage.output.totalTokenCount - firstText.tokens
        let laterSeconds = firstText.at.duration(to: lastToken) / .seconds(1)
        return BenchmarkSample(
            timestamp: timestamp,
            backend: backend,
            prompt: name,
            pass: pass,
            elapsedSeconds: elapsed / .seconds(1),
            timeToFirstTextMs: start.duration(to: firstText.at) / .milliseconds(1),
            firstTextTokens: firstText.tokens,
            inputTokens: usage.input.totalTokenCount,
            cachedInputTokens: usage.input.cachedTokenCount,
            outputTokens: usage.output.totalTokenCount,
            reasoningTokens: usage.output.reasoningTokenCount,
            tokensPerSecond: laterTokens >= Self.fewestTimedTokens && laterSeconds > 0
                ? Double(laterTokens) / laterSeconds : nil,
            totalMs: start.duration(to: end) / .milliseconds(1),
            peakAppMemoryMB: Double(memory.stop()) / 1_048_576,
            thermalStart: before.thermalState,
            thermalEnd: after.thermalState,
            batteryStart: before.batteryLevel,
            batteryEnd: after.batteryLevel,
            batteryState: after.batteryState)
    }
}

/// Watches this app's memory from creation until `stop()`.
private final class PeakMemory: Sendable {
    private let peak = OSAllocatedUnfairLock(initialState: PeakMemory.footprint())
    private let sampling: Task<Void, Never>

    init() {
        let peak = peak
        sampling = Task.detached(priority: .high) {
            while !Task.isCancelled {
                let now = PeakMemory.footprint()
                peak.withLock { $0 = max($0, now) }
                try? await Task.sleep(for: .milliseconds(20))
            }
        }
    }

    /// The highest footprint seen, in bytes.
    @discardableResult
    func stop() -> Int {
        sampling.cancel()
        let now = Self.footprint()
        return peak.withLock { $0 = max($0, now); return $0 }
    }

    /// What iOS counts against the app's memory limit.
    private static func footprint() -> Int {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(
            MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? Int(info.phys_footprint) : 0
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
