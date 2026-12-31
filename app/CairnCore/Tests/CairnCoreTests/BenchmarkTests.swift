import CairnCore
import Testing

@Suite("Benchmark export")
struct BenchmarkTests {
    @Test("CSV export includes headers and rows")
    func csv() {
        let sample = BenchmarkSample(
            promptName: "short-summary",
            backend: "system",
            timeToFirstTokenMs: 120,
            tokensPerSecond: 40,
            peakMemoryMB: 180,
            thermalStateStart: "nominal",
            thermalStateEnd: "nominal",
            batteryLevelDelta: 0
        )
        let text = BenchmarkSuite.csv([sample])
        #expect(text.contains("ttft_ms"))
        #expect(text.contains("short-summary"))
    }
}