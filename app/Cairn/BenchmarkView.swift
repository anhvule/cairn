import CairnCore
import Charts
import CoreTransferable
import FoundationModels
import SwiftUI

struct BenchmarkView: View {
    /// Starts by itself, for a run launched from the command line.
    var autostart: BenchmarkLaunch?

    @State private var samples: [BenchmarkSample] = []
    @State private var run: Task<Void, Never>?
    @State private var error: String?
    @State private var availability = Self.currentAvailability()

    private static let suite = BenchmarkRunner.Mode.passes(3)
    private static let sustained = BenchmarkRunner.Mode.sustained(.seconds(5 * 60))

    var body: some View {
        List {
            if let notice = availability.notice {
                Section {
                    AvailabilityNoticeView(notice: notice)
                }
            }
            Section {
                if run == nil {
                    Button("Run suite (3 passes)") { start(Self.suite) }
                        .disabled(availability != .available)
                    Button("Sustained run (5 min)") { start(Self.sustained) }
                        .disabled(availability != .available)
                } else {
                    HStack {
                        ProgressView()
                        Text("Running… \(samples.count) prompts done")
                    }
                    Button("Stop", role: .cancel) { run?.cancel() }
                }
            } footer: {
                Text("Model: \(LanguageModelBackend.stored.displayName). Keep Cairn open while it runs. Memory is Cairn's own: Apple's model runs outside the app, so its memory isn't counted.")
                    .foregroundStyle(Color.readableSecondary)
            }
            if let error {
                Section { Text(error).foregroundStyle(Color.readableError) }
            }
            if !samples.isEmpty {
                BenchmarkResults(samples: samples, isRunning: run != nil)
            }
        }
        .navigationTitle("Benchmark")
        .onDisappear { run?.cancel() }
        .task {
            availability = Self.currentAvailability()
            if let autostart, run == nil {
                run = Task { await autostart.perform(using: measure) }
            }
        }
    }

    /// Fixed replies in a UI test, so the screen doesn't depend on the simulator's model.
    private static var scriptedModel: (any LanguageModel)? {
        #if DEBUG
        DebugFixtures.scriptedModel
        #else
        nil
        #endif
    }

    private static func currentAvailability() -> ModelAvailability {
        scriptedModel == nil ? .current(for: .stored) : .available
    }

    private func start(_ mode: BenchmarkRunner.Mode) {
        run = Task {
            _ = await measure(mode)
            run = nil
        }
    }

    /// Runs and shows the results as they come in. A run that fails returns what
    /// it measured first.
    private func measure(_ mode: BenchmarkRunner.Mode) async -> BenchmarkOutcome {
        samples = []
        error = nil
        // A locked screen would suspend the app in the middle of a run.
        UIApplication.shared.isIdleTimerDisabled = true
        defer { UIApplication.shared.isIdleTimerDisabled = false }
        let backend = LanguageModelBackend.stored
        let runner = BenchmarkRunner(
            backend: Self.scriptedModel == nil ? backend.rawValue : "scripted",
            model: Self.scriptedModel ?? LanguageModelBackend.makeModel(backend),
            availability: {
                availability = Self.currentAvailability()
                return availability
            })
        do {
            for try await sample in runner.run(mode) { samples.append(sample) }
            return BenchmarkOutcome(samples: samples)
        } catch {
            self.error = "The run stopped. " + Self.explanation(error)
            return BenchmarkOutcome(samples: samples, failure: error)
        }
    }

    private static func explanation(_ error: any Error) -> String {
        let failure = error as? BenchmarkFailure
        if case BenchmarkFailure.Problem.missingUsage? = failure?.underlying {
            return "The model didn't report its token counts."
        }
        return switch failure?.reason {
        case .unavailable(let reason): reason.notice?.title ?? "The model isn't available."
        case .busy: "The model is busy."
        case .refused: "The model declined a prompt."
        case .tooLong: "A prompt didn't fit in the model's context."
        case .unsupportedLanguage: "The model doesn't support this language."
        case .failed, nil: "The model gave no answer."
        }
    }
}

/// What a run measured, and why it stopped if it didn't finish.
struct BenchmarkOutcome {
    var samples: [BenchmarkSample]
    var failure: (any Error)?
}

private struct BenchmarkResults: View {
    let samples: [BenchmarkSample]
    let isRunning: Bool

    var body: some View {
        Section(readable: "Speed over time") {
            if samples.contains(where: { $0.tokensPerSecond != nil }) {
                Chart(samples) { sample in
                    if let speed = sample.tokensPerSecond {
                        LineMark(
                            x: .value("Minutes", sample.elapsedSeconds / 60),
                            y: .value("Tokens per second", speed)
                        )
                        .foregroundStyle(by: .value("Prompt", sample.prompt))
                        .symbol(by: .value("Prompt", sample.prompt))
                    }
                }
                .chartXAxisLabel("Minutes")
                .chartYAxisLabel("Tokens per second")
                .frame(height: 220)
            } else {
                Text("No reply so far was long enough to time.")
                    .foregroundStyle(Color.readableSecondary)
            }
            ForEach(BenchmarkTrend.trends(in: samples)) { trend in
                LabeledContent(trend.prompt) {
                    Text("\(trend.early, format: .number.precision(.fractionLength(1))) → \(trend.late, format: .number.precision(.fractionLength(1))) tok/s (\(trend.change, format: .percent.precision(.fractionLength(0)).sign(strategy: .always())))")
                }
            }
            LabeledContent("Thermal state", value: thermalStates)
            LabeledContent("Battery", value: battery)
        }
        if !isRunning {
            Section {
                ShareLink(
                    "Export CSV",
                    item: BenchmarkCSV(text: BenchmarkSuite.csv(samples)),
                    preview: SharePreview("Cairn benchmark.csv")
                )
            }
        }
        Section(readable: "Results") {
            ForEach(samples) { sample in
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(sample.prompt), pass \(sample.pass)").font(.headline)
                    Text(Self.details(sample))
                        .font(.caption)
                        .foregroundStyle(Color.readableSecondary)
                }
            }
        }
    }

    /// Each state in the order it was reached, such as "nominal → fair".
    private var thermalStates: String {
        var states: [String] = []
        for state in samples.flatMap({ [$0.thermalStart, $0.thermalEnd] }).compactMap(\.self)
        where state != states.last {
            states.append(state)
        }
        return states.isEmpty ? "Not available" : states.joined(separator: " → ")
    }

    private var battery: String {
        guard let start = samples.first?.batteryStart, let end = samples.last?.batteryEnd else {
            return "Not available"
        }
        let state = samples.last?.batteryState.map { " (\($0))" } ?? ""
        return "\(start.formatted(.percent)) → \(end.formatted(.percent))\(state)"
    }

    private static func details(_ sample: BenchmarkSample) -> String {
        let first = sample.timeToFirstTextMs.map { "\(Int($0)) ms to first text" }
        let speed = sample.tokensPerSecond.map { String(format: "%.1f tok/s", $0) }
        return [
            first, speed, "\(sample.outputTokens) tokens",
            sample.reasoningTokens > 0 ? "\(sample.reasoningTokens) of them thinking" : nil,
            "\(Int(sample.peakAppMemoryMB)) MB peak in Cairn", sample.thermalEnd,
        ].compactMap(\.self).joined(separator: " · ")
    }
}

/// The export as a file, so it saves with a name and a `.csv` extension.
private struct BenchmarkCSV: Transferable {
    let text: String

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .commaSeparatedText) { Data($0.text.utf8) }
            .suggestedFileName("Cairn benchmark.csv")
    }
}

/// Runs the benchmark without tapping, for `simctl`, `devicectl` and Instruments:
///
///     -cairn-benchmark suite | sustained
///
/// Prints the CSV, then quits. A run that fails prints the samples it finished
/// and the error, and exits non-zero. The person's notes are never opened.
struct BenchmarkLaunch {
    let mode: BenchmarkRunner.Mode

    init?() {
        switch UserDefaults.standard.string(forKey: "cairn-benchmark") {
        case "suite": mode = .passes(3)
        case "sustained": mode = .sustained(.seconds(5 * 60))
        default: return nil
        }
    }

    @MainActor
    func perform(
        using measure: (BenchmarkRunner.Mode) async -> BenchmarkOutcome
    ) async {
        let outcome = await measure(mode)
        print(BenchmarkSuite.csv(outcome.samples), terminator: "")
        fflush(stdout)
        if let failure = outcome.failure {
            FileHandle.standardError.write(Data("benchmark failed: \(failure)\n".utf8))
            exit(EXIT_FAILURE)
        }
        exit(EXIT_SUCCESS)
    }
}
