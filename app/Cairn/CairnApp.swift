import CairnCore
import SwiftUI

@main
struct CairnApp: App {
    @State private var launch = Launch()

    var body: some Scene {
        WindowGroup {
            switch launch {
            case .ready(let engine):
                NoteListView(engine: engine)
                    .dynamicTypeSize(.xSmall ... .accessibility5)
            case .benchmark(let benchmark):
                NavigationStack {
                    BenchmarkView(autostart: benchmark)
                }
            case .failed(let message):
                ContentUnavailableView(
                    "Cairn can't open your notes",
                    systemImage: "exclamationmark.triangle",
                    description: Text(message)
                )
                .dynamicTypeSize(.xSmall ... .accessibility5)
            }
        }
    }
}

private enum Launch {
    case ready(CairnEngine)
    case benchmark(BenchmarkLaunch)
    case failed(String)

    @MainActor
    init() {
        do {
            if let benchmark = BenchmarkLaunch() {
                self = .benchmark(benchmark)
            } else {
                self = .ready(try Self.openEngine())
            }
        } catch {
            self = .failed(error.localizedDescription)
        }
    }

    @MainActor
    private static func openEngine() throws -> CairnEngine {
        #if DEBUG
        // Hosting a test run must never open, or migrate, the person's notes.
        let isTestHost = NSClassFromString("XCTestCase") != nil
        let backend = DebugAvailability.languageModelBackend() ?? LanguageModelBackend.stored
        let engine = try CairnEngine(
            storage: isTestHost ? .inMemory : .onDisk,
            model: LanguageModelBackend.makeModel(backend),
            availability: DebugAvailability.provider(for: backend) ?? { .current(for: backend) },
            contextBudget: DebugAvailability.contextBudget(for: backend)
        )
        // To get a voice note onto a simulator without the file picker:
        //     -cairn-import-audio <path>
        if let path = UserDefaults.standard.string(forKey: "cairn-import-audio") {
            try engine.capture(audio: URL(filePath: path))
        }
        return engine
        #else
        let backend = LanguageModelBackend.stored
        return try CairnEngine(
            model: LanguageModelBackend.makeModel(backend),
            availability: { .current(for: backend) },
            contextBudget: LanguageModelBackend.contextBudget(for: backend))
        #endif
    }
}
