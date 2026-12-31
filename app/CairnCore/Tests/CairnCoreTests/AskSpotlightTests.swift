@testable import CairnCore
import CoreSpotlight
import Foundation
import Testing

@MainActor
@Suite("Ask with the Spotlight tool")
struct AskSpotlightTests {
    @Test("The model is given Apple's search tool, and its result comes back")
    func toolIsCalled() async throws {
        // Asking the tool for help doesn't touch the index, which a simulator
        // can take minutes to bring up to date.
        let engine = try CairnEngine(
            storage: .inMemory,
            model: ScriptedModel(.call(tool: "spotlight_search") { _ in
                #"{"query": {"type": "help", "value": {"topic": ""}}}"#
            }),
            availability: { .available }, contextBudget: .words(4096), embedder: { nil })
        engine.askRetrievalBackend = .spotlightTool
        let conversation = AskConversationBox()

        var latest: Answer?
        for try await answer in engine.ask("What is on?", conversation: conversation) { latest = answer }

        let text = try #require(latest?.text)
        #expect(text.hasPrefix("From the tool: ") && text.count > 40, "\(text)")
        #expect(latest?.citations.isEmpty == true, "the tool found no notes")
        #expect(conversation.value.turns.count == 1)
    }

    @Test("Notes the tool finds are cited once each, in its order")
    func finds() {
        let notes = ["Buy oat milk", String(repeating: "long ", count: 200)].map {
            Note(id: UUID(), text: $0, createdAt: .now)
        }
        let finds = SpotlightFinds(notes: notes)
        #expect(finds.citations.isEmpty)
        finds.add([item(notes[1].id.uuidString), item("of another app")])
        finds.add([item(notes[0].id.uuidString), item(notes[1].id.uuidString)])

        #expect(finds.notes.map(\.id) == [notes[1].id, notes[0].id])
        #expect(finds.citations.map(\.noteID) == [notes[1].id, notes[0].id])
        #expect(finds.citations[0].passage.count == 400)
        #expect(finds.citations[1].passage == "Buy oat milk")
    }

    @Test("Notes that arrive after the last words are still cited, without repeating an answer that has them")
    func lateFinds() async throws {
        let note = Note(id: UUID(), text: "Buy oat milk", createdAt: .now)
        let finds = SpotlightFinds(notes: [note])
        let late = AsyncStream<String> { continuation in
            continuation.yield("Oat")
            continuation.yield("Oat milk.")
            continuation.finish()
        }
        var sent: [Answer] = []
        let last = try await finds.answers(from: late, text: { $0 }) { answer in
            sent.append(answer)
            if answer.text == "Oat milk." { finds.add([item(note.id.uuidString)]) }
        }
        #expect(sent.map(\.text) == ["Oat", "Oat milk.", "Oat milk."])
        #expect(sent.map(\.citations.count) == [0, 0, 1])
        #expect(last == sent.last)

        let again = AsyncStream<String> { $0.yield("Oat milk."); $0.finish() }
        sent = []
        _ = try await finds.answers(from: again, text: { $0 }) { sent.append($0) }
        #expect(sent.map(\.notes) == [[note]])
    }

    private func item(_ id: String) -> CSSearchableItem {
        CSSearchableItem(
            uniqueIdentifier: id, domainIdentifier: nil,
            attributeSet: CSSearchableItemAttributeSet(contentType: .text))
    }
}
