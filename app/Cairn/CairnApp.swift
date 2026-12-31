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
            case .benchmark(let engine, let benchmark):
                NavigationStack {
                    BenchmarkView(engine: engine, autostart: benchmark)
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
    case benchmark(CairnEngine, BenchmarkLaunch)
    case failed(String)

    @MainActor
    init() {
        do {
            if let benchmark = BenchmarkLaunch() {
                MLXLanguageModelLoader.shared.refresh()
                self = .benchmark(try CairnEngine(storage: .inMemory), benchmark)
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
        MLXLanguageModelLoader.shared.refresh()
        let backend = DebugAvailability.languageModelBackend() ?? LanguageModelBackend.stored
        let model = LanguageModelBackend.makeModel(backend)
        let engine = try CairnEngine(
            storage: isTestHost ? .inMemory : .onDisk,
            model: model,
            availability: DebugAvailability.provider() ?? { .system },
            contextBudget: DebugAvailability.contextBudget()
        )
        // To get a voice note onto a simulator without the file picker:
        //     -cairn-import-audio <path>
        if let path = UserDefaults.standard.string(forKey: "cairn-import-audio") {
            try engine.capture(audio: URL(filePath: path))
        }
        return engine
        #else
        MLXLanguageModelLoader.shared.refresh()
        let model = LanguageModelBackend.makeModel(LanguageModelBackend.stored)
        return try CairnEngine(model: model)
        #endif
    }
}
