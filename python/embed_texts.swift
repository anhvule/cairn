// Embeds texts.json with the app's own NLEmbedder on this Mac, for compare_embedders.sh.
import Foundation

struct Recording: Encodable {
    let texts: [String]
    let vectors: [[Float]]
}

func timed(_ what: String, runs: Int, _ work: (Int) async throws -> Void) async rethrows {
    var times: [Double] = []
    for run in 0..<runs {
        let start = ContinuousClock.now
        try await work(run)
        times.append((ContinuousClock.now - start) / .milliseconds(1))
    }
    times.sort()
    print(String(
        format: "EVAL speed,natural-language,\(what),runs,%d,median_ms,%.2f,max_ms,%.2f",
        runs, times[runs / 2], times[runs - 1]))
}

@main
struct EmbedTexts {
    static func main() async throws {
        let directory = URL(filePath: CommandLine.arguments[1])
        let texts = try JSONDecoder().decode(
            [String: [String]].self, from: Data(contentsOf: directory.appending(path: "texts.json")))

        try await timed("load-and-embed-one", runs: 5) { _ in _ = try await NLEmbedder()!.embed(["hello"]) }
        let embedder = NLEmbedder()!
        _ = try await embedder.embed(["hello"])
        for (what, group, passes) in [("question", "questions", 5), ("80-words", "passages", 3)] {
            let batch = texts[group]!
            try await timed("embed-\(what)", runs: batch.count * passes) {
                _ = try await embedder.embed([batch[$0 % batch.count]])
            }
        }

        let everything = texts["notes"]! + texts["questions"]!
        let recording = Recording(texts: everything, vectors: try await embedder.embed(everything))
        try JSONEncoder().encode(recording).write(to: directory.appending(path: "natural-language.json"))
    }
}
