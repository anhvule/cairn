import CairnCore
import Foundation
import Testing

/// Text Capture, exercised only through CairnCore's public API.
@MainActor
@Suite("Text capture")
struct CaptureTests {
    @Test("A captured note is returned with its text and listed")
    func captureSavesAndLists() throws {
        let engine = try makeEngine()

        let note = try engine.capture(text: "Buy milk")

        #expect(note.text == "Buy milk")
        #expect(engine.notes == [note])
    }

    @Test("Surrounding whitespace and newlines are trimmed")
    func captureTrimsText() throws {
        let engine = try makeEngine()

        let note = try engine.capture(text: "  \n Call Sam about the offsite \n ")

        #expect(note.text == "Call Sam about the offsite")
    }

    @Test("The newest note is first in the list")
    func newestFirst() throws {
        let clock = TestClock()
        let engine = try makeEngine(now: clock.next)

        let first = try engine.capture(text: "first")
        let second = try engine.capture(text: "second")
        let third = try engine.capture(text: "third")

        #expect(engine.notes == [third, second, first])
    }

    @Test("Empty or whitespace-only text is refused and nothing is saved",
          arguments: ["", "   ", "\n\t \n"])
    func emptyTextRefused(text: String) throws {
        let url = temporaryStoreURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        do {
            let engine = try makeEngine(.file(url))
            #expect(throws: CaptureError.emptyText) {
                try engine.capture(text: text)
            }
            #expect(engine.notes.isEmpty)
        }

        let reopened = try makeEngine(.file(url))

        #expect(reopened.notes.isEmpty)
    }

    @Test("Notes persist when the store is opened again, as on relaunch")
    func persistsAcrossInstances() throws {
        let url = temporaryStoreURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

        let clock = TestClock()
        var saved: [Note] = []
        do {
            let engine = try makeEngine(.file(url), now: clock.next)
            saved.append(try engine.capture(text: "older"))
            saved.append(try engine.capture(text: "newer"))
        }

        let reopened = try makeEngine(.file(url))

        #expect(reopened.notes == saved.reversed())
    }

    /// Runs only when no store exists at the default location yet, so it can
    /// never touch real notes, for example if the tests ever run hosted in the app.
    @Test("The default on-disk store keeps notes across instances",
          .enabled(if: !storeExists(at: CairnEngine.defaultStoreURL),
                   "a store already exists at the default location"))
    func defaultStorePersists() throws {
        let url = CairnEngine.defaultStoreURL
        #expect(url.isFileURL)
        #expect(url.lastPathComponent == "Cairn.store")
        defer { removeStoreFiles(at: url) }

        let note: Note
        do {
            let engine = try makeEngine(.onDisk)
            note = try engine.capture(text: "default store round trip \(UUID().uuidString)")
        }

        let reopened = try makeEngine(.onDisk)

        #expect(reopened.notes.contains(note))
    }
}

/// An engine that never reaches the system model.
@MainActor
private func makeEngine(
    _ storage: Storage = .inMemory,
    now: @escaping () -> Date = Date.init
) throws -> CairnEngine {
    try CairnEngine(
        storage: storage,
        now: now,
        model: ScriptedModel(.text([])),
        availability: { .appleIntelligenceOff },
        contextBudget: .words(4096)
    )
}

/// A clock that moves forward one second per call, so ordering is deterministic.
final class TestClock: @unchecked Sendable {
    private var current = Date(timeIntervalSince1970: 1_800_000_000)

    func next() -> Date {
        current = current.addingTimeInterval(1)
        return current
    }
}

private func temporaryStoreURL() -> URL {
    FileManager.default.temporaryDirectory
        .appending(path: "CairnTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        .appending(path: "Cairn.store")
}

private func storeExists(at url: URL) -> Bool {
    FileManager.default.fileExists(atPath: url.path(percentEncoded: false))
}

private func removeStoreFiles(at url: URL) {
    for suffix in ["", "-shm", "-wal"] {
        let path = url.path(percentEncoded: false) + suffix
        if FileManager.default.fileExists(atPath: path) {
            try? FileManager.default.removeItem(atPath: path)
        }
    }
}
