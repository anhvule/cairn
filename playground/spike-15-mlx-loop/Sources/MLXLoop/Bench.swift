import Foundation
import MLX

public struct BenchReport: Codable, Sendable {
    public var load: LoadResult
    public var device: String
    public var tokenizationSample: [String]
    public var results: [GenerationResult]
    public var mlxPeakBytes: Int
    public var footprintBytesAtEnd: Int
    public var thermalStateAtStart: Int
    public var thermalStateAtEnd: Int
}

public enum Bench {
    /// Short prompts with answers that can be judged by reading them.
    public static let prompts = [
        "What is 17 × 24? Reply with the number only.",
        "A shop sells pens at 3 for $2. How much do 12 pens cost? Explain in one sentence.",
        "Give this note a title of at most five words: 'We are overspending on cloud infra. Move the staging cluster to spot instances before March.'",
        "List three tags for this note, comma separated: 'Interviewed two backend candidates. Priya was strong on databases; follow up next week.'",
        "Summarize in one sentence: 'The launch moved from May to June because the payment review is late. Marketing needs the new date by Friday. Nobody has told support yet.'",
        "Using only this note, who has not been told? Note: 'The launch moved to June. Marketing has the new date. Support has not been told.'",
        "Translate to French: 'I will call you tomorrow morning.'",
        "What is the capital of Australia?",
        "Write a haiku about a phone getting warm.",
        "Explain what a token is to an iOS developer in two sentences.",
    ]

    public static func run(
        loop: RawLoop, device: String, progress: @escaping @Sendable (String) -> Void
    ) async throws -> BenchReport {
        let thermalAtStart = ProcessInfo.processInfo.thermalState.rawValue
        progress("Tokenizing")
        let sample = await loop.tokenize("Cairn tokenizes on-device: 17 × 24 = 408.")
        // The first run compiles GPU kernels, so it is thrown away.
        progress("Warm-up")
        _ = try await loop.generate(prompt: "Hello", maxTokens: 8)
        Memory.peakMemory = 0

        var results: [GenerationResult] = []
        for (index, prompt) in prompts.enumerated() {
            progress("Prompt \(index + 1) of \(prompts.count)")
            results.append(try await loop.generate(prompt: prompt))
        }
        return BenchReport(
            load: loop.load,
            device: device,
            tokenizationSample: sample.map { "\($0.id) \($0.piece.debugDescription)" },
            results: results,
            mlxPeakBytes: Memory.peakMemory,
            footprintBytesAtEnd: physicalFootprint(),
            thermalStateAtStart: thermalAtStart,
            thermalStateAtEnd: ProcessInfo.processInfo.thermalState.rawValue)
    }
}

/// Progress for the Mac's console. stderr is not buffered, so lines arrive as they happen.
public func log(_ line: String) {
    FileHandle.standardError.write(Data((line + "\n").utf8))
}

/// What iOS counts against the app's memory limit.
public func physicalFootprint() -> Int {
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
