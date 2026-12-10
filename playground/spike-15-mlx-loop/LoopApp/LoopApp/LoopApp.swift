import MLXLoop
import SwiftUI

@main
struct LoopApp: App {
    var body: some Scene {
        WindowGroup { ContentView() }
    }
}

/// Model folders are copied into Documents/models from the Mac (see the README).
private var modelsFolder: URL { URL.documentsDirectory.appending(path: "models") }

private func megabytes(_ bytes: Int) -> String { "\(bytes / 1_000_000) MB" }

@MainActor @Observable
final class Model {
    var folders: [String] = []
    var selected = ""
    var prompt = "Why is the sky blue?"
    var output = ""
    var status = ""
    var busy = false
    private var loop: RawLoop?

    func refresh() {
        folders = ((try? FileManager.default.contentsOfDirectory(atPath: modelsFolder.path)) ?? [])
            .filter { !$0.hasPrefix(".") }.sorted()
        if !folders.contains(selected) { selected = folders.first ?? "" }
        status = folders.isEmpty ? "No models in Documents/models" : "Ready"
    }

    private func loaded(_ name: String) async throws -> RawLoop {
        if let loop, loop.load.model == name { return loop }
        loop = nil
        status = "Loading \(name)…"
        let new = try await RawLoop.load(directory: modelsFolder.appending(path: name))
        loop = new
        return new
    }

    func generate() async {
        busy = true
        defer { busy = false }
        output = ""
        do {
            let loop = try await loaded(selected)
            status = "Generating…"
            let (stream, continuation) = AsyncStream.makeStream(of: String.self)
            let reader = Task { for await text in stream { output += text } }
            let result = try await loop.generate(prompt: prompt) { continuation.yield($0) }
            continuation.finish()
            await reader.value
            status = String(
                format: "%.1f tok/s · first token %.2f s · %d tokens · ",
                result.tokensPerSecond, result.timeToFirstToken, result.outputTokens)
                + "footprint \(megabytes(physicalFootprint()))"
        } catch {
            status = "Error: \(error)"
        }
    }

    /// `-bench <folder>` runs the fixed prompts and writes Documents/bench-<folder>.json.
    func bench(_ name: String) async {
        busy = true
        defer { busy = false }
        UIApplication.shared.isIdleTimerDisabled = true
        defer { UIApplication.shared.isIdleTimerDisabled = false }
        do {
            log("Loading \(name)")
            let loop = try await loaded(name)
            let device = "\(UIDevice.current.systemName) \(UIDevice.current.systemVersion)"
            let report = try await Bench.run(loop: loop, device: device) { line in
                log(line)
            }
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(report)
                .write(to: URL.documentsDirectory.appending(path: "bench-\(name).json"))
            status = "Benchmark of \(name) written"
        } catch {
            status = "Error: \(error)"
        }
        log("BENCH-DONE \(status)")
    }
}

struct ContentView: View {
    @State private var model = Model()

    var body: some View {
        NavigationStack {
            Form {
                Picker("Model", selection: $model.selected) {
                    ForEach(model.folders, id: \.self) { Text($0) }
                }
                TextField("Prompt", text: $model.prompt, axis: .vertical)
                Button("Generate") { Task { await model.generate() } }
                    .disabled(model.busy || model.selected.isEmpty)
                Section("Output") { Text(model.output).textSelection(.enabled) }
                Section("Status") { Text(model.status) }
            }
            .navigationTitle("Raw MLX loop")
        }
        .task {
            model.refresh()
            let arguments = ProcessInfo.processInfo.arguments
            if let flag = arguments.firstIndex(of: "-bench"), flag + 1 < arguments.count {
                await model.bench(arguments[flag + 1])
            }
        }
    }
}
