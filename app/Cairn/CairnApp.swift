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
            case .failed(let message):
                ContentUnavailableView(
                    "Cairn can't open your notes",
                    systemImage: "exclamationmark.triangle",
                    description: Text(message)
                )
            }
        }
    }
}

private enum Launch {
    case ready(CairnEngine)
    case failed(String)

    @MainActor
    init() {
        do {
            self = .ready(try CairnEngine())
        } catch {
            self = .failed(error.localizedDescription)
        }
    }
}
