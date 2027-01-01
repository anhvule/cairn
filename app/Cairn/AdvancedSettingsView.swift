import CairnCore
import SwiftUI

/// Experimental toggles: Ask retrieval ([#13](https://github.com/anhvule/cairn/issues/13)), embedder ([#17](https://github.com/anhvule/cairn/issues/17)), and language model ([#16](https://github.com/anhvule/cairn/issues/16), [#19](https://github.com/anhvule/cairn/issues/19)).
struct AdvancedSettingsView: View {
    @Bindable var engine: CairnEngine
    @State private var backend = LanguageModelBackend.stored
    @State private var embedder = EmbedderChoice.stored
    private let weights = ModelWeightsManager.live

    var body: some View {
        Form {
            Section {
                Picker("Ask retrieval", selection: $engine.askRetrievalBackend) {
                    Text("Cairn index").tag(AskRetrievalBackend.cairnIndex)
                    Text("Spotlight tool (experiment)").tag(AskRetrievalBackend.spotlightTool)
                }
                .modifier(ReadableChoices())
                .accessibilityIdentifier("retrieval-picker")
            } footer: {
                Text("Spotlight compares Apple's index with Cairn's semantic search. Default stays on Cairn.")
                    .foregroundStyle(Color.readableSecondary)
            }
            Section(readable: "Semantic search") {
                Picker("Embedder", selection: $embedder) {
                    ForEach(EmbedderChoice.allCases, id: \.self) { choice in
                        Text(choice.displayName).tag(choice)
                    }
                }
                .modifier(ReadableChoices())
                .accessibilityIdentifier("embedder-picker")
                .onChange(of: embedder) {
                    engine.setEmbedderChoice(embedder)
                }
                if let problem = embedder.problem {
                    Label(
                        "\(problem) Until then, search matches words only. Steps are in python/README.md.",
                        systemImage: "exclamationmark.triangle"
                    )
                    .font(.footnote)
                    .foregroundStyle(Color.readableSecondary)
                    .accessibilityIdentifier("embedder-problem")
                }
            }
            Section(readable: "Language model") {
                Picker("Backend", selection: $backend) {
                    ForEach(LanguageModelBackend.allCases, id: \.self) { choice in
                        Text(choice.displayName).tag(choice)
                    }
                }
                .modifier(ReadableChoices())
                .accessibilityIdentifier("backend-picker")
                .onChange(of: backend) {
                    LanguageModelBackend.stored = backend
                    use(backend)
                }
                if backend == .mlx, let notice = MLXLanguageModelLoader.shared.availability.notice {
                    AvailabilityNoticeView(notice: notice)
                }
            }
            if backend == .mlx {
                ModelWeightsView(manager: weights) { offering in
                    weights.use(offering)
                    use(.mlx)
                } delete: { offering in
                    // Stored and applied by the picker's `onChange`.
                    if weights.delete(offering) { backend = .system }
                }
            }
            if let freed = weights.lastFreedBytes {
                FreedSpaceView(bytes: freed)
            }
        }
        .navigationTitle("Advanced")
        .onAppear {
            // Weights may have been copied here, or a failed load may work now.
            if backend == .mlx { use(.mlx) }
        }
        .task { await weights.resume() }
    }

    private func use(_ backend: LanguageModelBackend) {
        #if DEBUG
        // Keep the model and availability this launch was told to pretend.
        if DebugFixtures.scriptedModel != nil || DebugAvailability.isPretending { return }
        #endif
        engine.setLanguageModelBackend(backend)
    }
}

/// A menu picker cuts its value short in large text, so large text opens a list.
private struct ReadableChoices: ViewModifier {
    @Environment(\.dynamicTypeSize) private var textSize

    func body(content: Content) -> some View {
        if textSize.isAccessibilitySize {
            content.pickerStyle(.navigationLink)
        } else {
            content
        }
    }
}
