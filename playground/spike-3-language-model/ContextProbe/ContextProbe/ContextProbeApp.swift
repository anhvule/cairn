import FoundationModels
import SwiftUI

// Throwaway: prints the two facts issue #3 asks for. Run it on a real iPhone.

@Generable
struct NoteLabels {
    var title: String
    var tags: [String]
}

func probeReport() async -> String {
    let model = SystemLanguageModel.default
    let sentence = "We're overspending on infra, so revisit the hosting bill on Friday."
    let paragraph = Array(repeating: sentence, count: 10).joined(separator: " ")
    var lines = [
        "iOS: \(ProcessInfo.processInfo.operatingSystemVersionString)",
        "availability: \(model.availability)",
        "contextSize: \(model.contextSize)",
    ]
    do {
        lines.append("tokenCount, 1 sentence (\(sentence.count) chars): \(try await model.tokenCount(for: sentence))")
        lines.append("tokenCount, 10 sentences (\(paragraph.count) chars): \(try await model.tokenCount(for: paragraph))")
        lines.append("tokenCount, NoteLabels schema: \(try await model.tokenCount(for: NoteLabels.generationSchema))")
    } catch {
        lines.append("tokenCount failed: \(error)")
    }
    return lines.joined(separator: "\n")
}

@main
struct ContextProbeApp: App {
    @State private var report = "Measuring…"

    var body: some Scene {
        WindowGroup {
            VStack(alignment: .leading, spacing: 16) {
                Text(report).font(.body.monospaced()).textSelection(.enabled)
                ShareLink("Share report", item: report)
            }
            .padding()
            .task {
                report = await probeReport()
                print(report)
            }
        }
    }
}
