import CairnCore
import SwiftUI

/// Experimental toggles, including Ask retrieval backend ([#13](https://github.com/anhvule/cairn/issues/13)).
struct AdvancedSettingsView: View {
    @Bindable var engine: CairnEngine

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
        }
        .navigationTitle("Advanced")
    }
}