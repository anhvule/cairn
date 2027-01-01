import Foundation
import MLXLoop

// Times the app's benchmark prompts on this Mac's GPU with spike 15's raw loop:
//
//     MacBenchmark <model folder> [passes]
//
// It does not go through Apple's LanguageModelSession, which needs macOS 27.

// The same prompts and token cap as BenchmarkSuite in CairnCore.
let prompts: [(name: String, text: String)] = [
    ("short-summary", "Summarize this note in one sentence:\n\nBuy oat milk and call Sam about hiring."),
    ("medium-summary", "Summarize this note:\n\n" + String(repeating: "We discussed the roadmap and budgets. ", count: 40)),
    ("question", """
        Answer from these notes only. What groceries did I note this week?

        Monday: buy oat milk and rice. Tuesday: call Sam about hiring. \
        Thursday: we are out of coffee and eggs.
        """),
    ("long-answer", "Write a packing checklist for a week of hiking, with a reason for each item."),
]

func loadAverage() -> Double {
    var loads = [Double](repeating: 0, count: 3)
    getloadavg(&loads, 3)
    return loads[0]
}

func sysctl(_ name: String) -> String {
    var size = 0
    sysctlbyname(name, nil, &size, nil, 0)
    var bytes = [UInt8](repeating: 0, count: size)
    sysctlbyname(name, &bytes, &size, nil, 0)
    return String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
}

let folder = URL(filePath: CommandLine.arguments[1])
let passes = CommandLine.arguments.count > 2 ? Int(CommandLine.arguments[2])! : 3
let loop = try await RawLoop.load(directory: folder)
log("Loaded in \(loop.load.loadSeconds) s, footprint \(loop.load.footprintBytesAfterLoad / 1_048_576) MB")
// The first run compiles GPU kernels, so it is thrown away.
_ = try await loop.generate(prompt: "Hello", maxTokens: 8)

let system = ProcessInfo.processInfo.operatingSystemVersion
let machine = "Mac (\(sysctl("hw.model")))"
print("timestamp,device,os,build,backend,prompt,pass,first_token_ms,input_tokens,output_tokens,tokens_per_s,app_memory_mb,load_average")
for pass in 1...passes {
    for prompt in prompts {
        let time = Date().formatted(.iso8601)
        let load = loadAverage()
        let result = try await loop.generate(prompt: prompt.text, maxTokens: 256)
        print([
            time, "\"\(machine)\"", "macOS \(system.majorVersion).\(system.minorVersion).\(system.patchVersion)",
            "Release", "mlx \(loop.load.model) (raw loop)", prompt.name, "\(pass)",
            String(format: "%.0f", result.timeToFirstToken * 1000),
            "\(result.promptTokens)", "\(result.outputTokens)",
            // Too few tokens to time, as in the app.
            result.outputTokens >= 50 ? String(format: "%.1f", result.tokensPerSecond) : "",
            "\(physicalFootprint() / 1_048_576)", String(format: "%.0f", load),
        ].joined(separator: ","))
    }
}
