import CairnCore
import SwiftUI

/// Experimental toggles: Ask retrieval ([#13](https://github.com/anhvule/cairn/issues/13)), embedder ([#17](https://github.com/anhvule/cairn/issues/17)), and language model ([#16](https://github.com/anhvule/cairn/issues/16)).
struct AdvancedSettingsView: View {
    @Bindable var engine: CairnEngine
    @State private var backend = LanguageModelBackend.stored
    @State private var mlxFolder = MLXLanguageModelLoader.shared.selectedFolderName ?? ""
    @State private var embedder = EmbedderChoice.stored

    var body: some View {
        Form {
            Section {
                Picker("Ask retrieval", selection: $engine.askRetrievalBackend) {
                    Text("Cairn index").tag(AskRetrievalBackend.cairnIndex)
                    Text("Spotlight tool (experiment)").tag(AskRetrievalBackend.spotlightTool)
                }
            } footer: {
                Text("Spotlight compares Apple's index with Cairn's semantic search. Default stays on Cairn.")
            }
            Section("Semantic search") {
                Picker("Embedder", selection: $embedder) {
                    ForEach(EmbedderChoice.allCases, id: \.self) { choice in
                        Text(choice.displayName).tag(choice)
                    }
                }
                .onChange(of: embedder) {
                    engine.setEmbedderChoice(embedder)
                }
                Text("Place the converted Core ML package at Documents/embeddings/sentence.mlpackage. Steps are in python/README.md.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Section("Language model") {
                Picker("Backend", selection: $backend) {
                    ForEach(LanguageModelBackend.allCases, id: \.self) { choice in
                        Text(choice.displayName).tag(choice)
                    }
                }
                .onChange(of: backend) {
                    LanguageModelBackend.stored = backend
                }
                if backend == .mlx {
                    TextField("Model folder under Documents/models/", text: $mlxFolder)
                    Button("Save MLX folder name") {
                        UserDefaults.standard.set(mlxFolder, forKey: "cairn.mlx-model-folder")
                        MLXLanguageModelLoader.shared.refresh()
                    }
                    Text("Copy a quantized model folder from the Mac (see playground/spike-15-mlx-loop). Restart the app after switching backends.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("Advanced")
        .onAppear { MLXLanguageModelLoader.shared.refresh() }
    }
}