@testable import CairnCore
import CoreSpotlight
import Foundation
import Testing

@MainActor
@Suite("Core Spotlight indexing")
struct SpotlightIndexTests {
    /// What Spotlight would hold, by identifier.
    @MainActor private final class Recorder {
        var items: [String: CSSearchableItem] = [:]
        var saves = 0
        /// Set to answer a clearing later, by calling `finishClearing`.
        var holdsClearing = false
        var finishClearing: (() -> Void)?

        var index: SpotlightIndex {
            SpotlightIndex(
                domain: "dev.cairn.tests",
                save: { items in
                    self.saves += 1
                    for item in items { self.items[item.uniqueIdentifier] = item }
                },
                delete: { ids in ids.forEach { self.items[$0] = nil } },
                clear: { done in
                    self.finishClearing = {
                        self.items = self.items.filter { $0.value.domainIdentifier != "dev.cairn.tests" }
                        done()
                    }
                    if !self.holdsClearing { self.finishClearing?() }
                })
        }

        func attributes(_ note: Note) -> CSSearchableItemAttributeSet? {
            items[note.id.uuidString]?.attributeSet
        }
    }

    private let recorder = Recorder()

    private func engine(
        _ storage: Storage = .inMemory, availability: ModelAvailability = .appleIntelligenceOff
    ) throws -> CairnEngine {
        try CairnEngine(
            storage: storage,
            model: ScriptedModel(enrichment: { _ in
                enrichmentJSON(title: "Milk run", tags: ["shopping"], summary: "Milk to buy.")
            }),
            availability: { availability }, contextBudget: .words(4096), embedder: { nil },
            spotlight: recorder.index)
    }

    @Test("A captured note is indexed under the given domain")
    func capture() throws {
        let note = try engine().capture(text: "Buy oat milk")
        #expect(recorder.items[note.id.uuidString]?.domainIdentifier == "dev.cairn.tests")
        #expect(recorder.attributes(note)?.textContent == "Buy oat milk")
        #expect(recorder.attributes(note)?.title == "Buy oat milk")
    }

    @Test("Edits to the text, title, summary and tags reach Spotlight")
    func edits() throws {
        let engine = try engine()
        let note = try engine.capture(text: "Buy oat milk")
        try engine.setText("Buy soy milk", of: note.id)
        #expect(recorder.attributes(note)?.textContent == "Buy soy milk")
        try engine.setTitle("Groceries", of: note.id)
        #expect(recorder.attributes(note)?.title == "Groceries")
        try engine.setSummary("Milk without cows.", of: note.id)
        #expect(recorder.attributes(note)?.contentDescription == "Milk without cows.")
        try engine.setTags(["food"], of: note.id)
        #expect(recorder.attributes(note)?.keywords == ["food"])
        #expect(recorder.items.count == 1)
    }

    @Test("What Enrichment adds reaches Spotlight, once")
    func enrichment() async throws {
        let engine = try engine(availability: .available)
        let note = try engine.capture(text: "Buy oat milk")
        await engine.enrichPending()
        #expect(recorder.attributes(note)?.title == "Milk run")
        #expect(recorder.attributes(note)?.keywords == ["shopping"])
        #expect(recorder.saves == 2, "the capture and its Enrichment")
    }

    @Test("A deleted note leaves Spotlight, and so does one whose text is emptied")
    func removal() async throws {
        let engine = try engine()
        let note = try engine.capture(text: "Buy oat milk")
        let audio = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).m4a")
        try Data([0]).write(to: audio)
        defer { try? FileManager.default.removeItem(at: audio) }
        let voice = try engine.capture(audio: audio)
        #expect(recorder.attributes(voice) == nil, "no words yet")
        try engine.setText("Call the dentist", of: voice.id)
        #expect(recorder.attributes(voice)?.textContent == "Call the dentist")

        try engine.setText("", of: voice.id)
        #expect(recorder.attributes(voice) == nil)
        try engine.delete(note.id)
        #expect(recorder.items.isEmpty)
    }

    @Test("Opening a store indexes the notes already in it")
    func reopening() throws {
        let url = URL.temporaryDirectory.appending(path: "CairnTests-\(UUID().uuidString)/Cairn.store")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let note = try engine(.file(url)).capture(text: "Buy oat milk")
        recorder.items = [:]
        _ = try engine(.file(url))
        #expect(recorder.attributes(note)?.textContent == "Buy oat milk")
    }

    @Test("Opening a store removes items whose notes are gone, and no other app's")
    func leftovers() throws {
        let url = URL.temporaryDirectory.appending(path: "CairnTests-\(UUID().uuidString)/Cairn.store")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let note = try engine(.file(url)).capture(text: "Buy oat milk")
        for (id, domain) in [("gone", "dev.cairn.tests"), ("other", "com.example")] {
            recorder.items[id] = CSSearchableItem(
                uniqueIdentifier: id, domainIdentifier: domain,
                attributeSet: CSSearchableItemAttributeSet(contentType: .text))
        }
        _ = try engine(.file(url))
        #expect(Set(recorder.items.keys) == [note.id.uuidString, "other"])
    }

    // Without its answer no note would be indexed after a launch.
    @Test("The device's own Spotlight index answers when it has been cleared")
    func realClearing() async throws {
        var asked = false
        SpotlightIndex(domain: "dev.cairn.tests.\(UUID().uuidString)").rebuild {
            asked = true
            return []
        }
        // How long is up to iOS: 30 seconds in a simulator that had just started.
        try await eventually(within: .seconds(180)) { asked }
    }

    @Test("Notes captured or deleted while Spotlight is being cleared end up right")
    func changesWhileClearing() throws {
        let url = URL.temporaryDirectory.appending(path: "CairnTests-\(UUID().uuidString)/Cairn.store")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let old = try engine(.file(url)).capture(text: "Buy oat milk")
        recorder.holdsClearing = true
        let engine = try engine(.file(url))
        let new = try engine.capture(text: "Call the dentist")
        try engine.delete(old.id)
        recorder.finishClearing?()
        #expect(Set(recorder.items.keys) == [new.id.uuidString])
    }
}
