@testable import CairnCore
import Foundation
import Testing

@Suite("Core Spotlight indexing")
struct SpotlightIndexTests {
    @Test("Indexing a note does not throw")
    func indexesNote() {
        let note = Note(id: UUID(), text: "Buy oat milk", createdAt: .init())
        SpotlightIndex.index(note: note)
        SpotlightIndex.remove(noteID: note.id)
    }
}