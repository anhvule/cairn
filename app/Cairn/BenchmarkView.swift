import CairnCore
import SwiftUI

struct BenchmarkView: View {
    let engine: CairnEngine

    @State private var samples: [BenchmarkSample] = []
    @State private var running = false
    @State private var error: String?

    var body: some View {
        List {
            Section {
                Button(running ? "Running…" : "Run suite") { run(sustained: false) }
                    .disabled(running || engine.availability != .available)
                Button("Sustained run (~3 min)") { run(sustained: true) }
                    .disabled(running || engine.availability != .available)
            } footer: {
                Text("Uses streamed summaries with os_signpost intervals for Instruments.")
                    .foregroundStyle(Color.readableSecondary)
            }
            if let error {
                Section { Text(error).foregroundStyle(Color.readableError) }
            }
            if !samples.isEmpty {
                Section(readable: "Results") {
                    ForEach(samples) { sample in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(sample.promptName).font(.headline)
                            Text(
                                "TTFT \(Int(sample.timeToFirstTokenMs)) ms · "
                                    + String(format: "%.1f tok/s", sample.tokensPerSecond)
                                    + " · \(Int(sample.peakMemoryMB)) MB peak"
                            )
                            .font(.caption)
                            .foregroundStyle(Color.readableSecondary)
                        }
                    }
                }
                Section {
                    ShareLink(
                        "Export CSV",
                        item: BenchmarkSuite.csv(samples),
                        preview: SharePreview("Cairn benchmark.csv")
                    )
                }
            }
        }
        .navigationTitle("Benchmark")
    }

    private func run(sustained: Bool) {
        running = true
        error = nil
        Task {
            do {
                samples = try await BenchmarkRunner.run(engine: engine, sustained: sustained)
            } catch {
                self.error = error.localizedDescription
            }
            running = false
        }
    }
}