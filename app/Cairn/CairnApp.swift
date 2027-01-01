import CairnCore
import SwiftUI

@main
struct CairnApp: App {
    @State private var launch = Launch()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            Group {
                switch launch {
                case .ready(let engine):
                    NoteListView(engine: engine)
                        .tint(.readableTint)
                case .benchmark(let benchmark):
                    NavigationStack {
                        BenchmarkView(autostart: benchmark)
                    }
                    .tint(.readableTint)
                case .failed(let message):
                    ContentUnavailableView(
                        "Cairn can't open your notes",
                        systemImage: "exclamationmark.triangle",
                        description: Text(message)
                    )
                }
            }
            .onChange(of: scenePhase, initial: true) {
                // A model may have arrived while Cairn was away. It is installed
                // here, whatever screen is open.
                guard case .ready = launch else { return }
                ModelWeightsManager.live.isInFront = scenePhase != .background
                guard scenePhase == .active else { return }
                Task { await ModelWeightsManager.live.resume() }
            }
            .onReceive(NotificationCenter.default.publisher(
                for: UIApplication.didReceiveMemoryWarningNotification)
            ) { _ in
                // About 1 GB, by far the most Cairn holds. The next question loads it again.
                MLXLanguageModelLoader.shared.unload()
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
        let scripted = DebugFixtures.scriptedModel
        let engine = try CairnEngine(
            storage: isTestHost || DebugFixtures.usesMemoryStore ? .inMemory : .onDisk,
            model: scripted ?? LanguageModelBackend.makeModel(backend),
            availability: DebugAvailability.provider(for: backend)
                ?? { scripted == nil ? .current(for: backend) : .available },
            contextBudget: scripted == nil
                ? DebugAvailability.contextBudget(for: backend)
                : ContextBudget(contextSize: 4096) { $0.count / 4 }
        )
        try DebugFixtures.seed(engine)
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
