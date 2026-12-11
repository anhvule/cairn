import CairnCore
import Foundation
import Testing

/// Voice Capture through CairnCore's public API. The words come from a stand-in
/// transcriber, to control when and how transcription ends; real speech is
/// tested on a phone, in `Device/`.
@MainActor
@Suite("Voice capture")
struct VoiceCaptureTests {
    @Test("A voice note is saved and listed while it is still being transcribed")
    func savedBeforeTranscription() async throws {
        let transcriber = HeldTranscriber()
        let engine = try makeEngine(transcriber: transcriber)

        let note = try engine.capture(audio: try makeClip())

        #expect(note.transcription == .pending)
        #expect(note.text.isEmpty)
        #expect(engine.notes == [note])

        await transcriber.finish(with: " Call Sam about the offsite ")
        await engine.transcribePending()

        #expect(engine.notes.first?.text == "Call Sam about the offsite")
        #expect(engine.notes.first?.transcription == .done)
    }

    @Test("The audio is kept, byte for byte, after the original is deleted")
    func audioKept() async throws {
        let url = temporaryDirectory().appending(path: "Cairn.store")
        let clip = try makeClip()
        let bytes = try Data(contentsOf: clip)
        do {
            let engine = try makeEngine(.file(url), transcribe: { _ in "hello" })
            try engine.capture(audio: clip)
            await engine.transcribePending()
        }
        try FileManager.default.removeItem(at: clip)

        let reopened = try makeEngine(.file(url))

        let audio = try #require(reopened.notes.first?.audioURL)
        #expect(audio.pathExtension == "m4a")
        #expect(try Data(contentsOf: audio) == bytes)
    }

    @Test("An audio file that can't be read leaves no note behind")
    func missingFile() throws {
        let engine = try makeEngine()

        #expect(throws: (any Error).self) {
            try engine.capture(audio: URL.temporaryDirectory.appending(path: "no-such-clip.m4a"))
        }
        #expect(engine.notes.isEmpty)
    }

    @Test("A note still waiting when the app closed is transcribed at the next launch")
    func resumesAtLaunch() async throws {
        let url = temporaryDirectory().appending(path: "Cairn.store")
        do {
            let engine = try makeEngine(.file(url), transcribe: { _ in
                throw TranscriptionError.notReady
            })
            try engine.capture(audio: try makeClip())
            await engine.transcribePending()
            #expect(engine.notes.first?.transcription == .pending)
        }

        let reopened = try makeEngine(.file(url), transcribe: { _ in "caught up" })
        await reopened.transcribePending()

        #expect(reopened.notes.first?.text == "caught up")
    }

    @Test("Each way transcription can end is recorded", arguments: [
        (TranscriptionError.unavailable, TranscriptionStatus.unavailable),
        (TranscriptionError.unsupportedLanguage, TranscriptionStatus.unsupportedLanguage),
    ])
    func failures(error: TranscriptionError, status: TranscriptionStatus) async throws {
        let engine = try makeEngine(transcribe: { _ in throw error })

        try engine.capture(audio: try makeClip())
        await engine.transcribePending()

        #expect(engine.notes.first?.transcription == status)
    }

    @Test("Silence is recorded as no speech and is never enriched")
    func silence() async throws {
        let prompts = Prompts()
        let engine = try makeEngine(
            model: prompts.model, availability: .available, transcribe: { _ in " " })

        try engine.capture(audio: try makeClip())
        await engine.transcribePending()
        await engine.enrichPending()

        #expect(engine.notes.first?.transcription == .noSpeech)
        #expect(await prompts.all.isEmpty)
    }

    @Test("A failed transcription can be retried")
    func retry() async throws {
        let attempts = Attempts()
        let engine = try makeEngine(transcribe: { _ in
            if await attempts.next() == 1 { throw CocoaError(.fileReadCorruptFile) }
            return "second time lucky"
        })
        let note = try engine.capture(audio: try makeClip())
        await engine.transcribePending()
        #expect(engine.notes.first?.transcription == .failed)

        try engine.retryTranscription(of: note.id)
        await engine.transcribePending()

        #expect(engine.notes.first?.text == "second time lucky")
    }

    @Test("A corrected transcript is the note's text, and is kept")
    func correction() async throws {
        let url = temporaryDirectory().appending(path: "Cairn.store")
        do {
            let engine = try makeEngine(.file(url), transcribe: { _ in "by the milk" })
            let note = try engine.capture(audio: try makeClip())
            await engine.transcribePending()

            try engine.setText("Buy the milk", of: note.id)
            try engine.retryTranscription(of: note.id)
            await engine.transcribePending()

            #expect(engine.notes.first?.text == "Buy the milk")
        }

        let reopened = try makeEngine(.file(url))

        #expect(reopened.notes.first?.text == "Buy the milk")
        #expect(reopened.notes.first?.isTextEdited == true)
    }

    @Test("Text written while transcription runs is not overwritten by it")
    func writtenDuringTranscription() async throws {
        let transcriber = HeldTranscriber()
        let engine = try makeEngine(transcriber: transcriber)
        let note = try engine.capture(audio: try makeClip())
        let transcribing = Task { await engine.transcribePending() }
        await transcriber.someoneWaiting()

        try engine.setText("My own words", of: note.id)
        await transcriber.finish(with: "the machine's words")
        await transcribing.value

        #expect(engine.notes.first?.text == "My own words")
        #expect(engine.notes.first?.transcription == .done)
    }

    @Test("An Enrichment made from the words before a correction is dropped")
    func staleEnrichmentDropped() async throws {
        let gate = HeldTranscriber()
        let prompts = Prompts()
        let model = ScriptedModel(enrichment: { request in
            if request.prompt.contains("by the milk") {
                _ = await gate.words()
                return enrichmentJSON(title: "Old words")
            }
            await prompts.add(request.prompt)
            return enrichmentJSON(title: "New words")
        })
        let engine = try makeEngine(
            model: model, availability: .available, transcribe: { _ in "by the milk" })
        let note = try engine.capture(audio: try makeClip())
        await engine.transcribePending()
        let enriching = Task { await engine.enrichPending() }
        await gate.someoneWaiting()

        try engine.setText("Buy the milk", of: note.id)
        await gate.finish(with: "")
        await enriching.value

        #expect(engine.notes.first?.title == "New words")
        #expect(engine.notes.first?.enrichment == .done)
    }

    @Test("Emptying a transcript removes what was made from it, but not the person's own fields")
    func emptiedTranscript() async throws {
        let prompts = Prompts()
        let engine = try makeEngine(
            model: prompts.model, availability: .available, transcribe: { _ in "by the milk" })
        let note = try engine.capture(audio: try makeClip())
        await engine.transcribePending()
        await engine.enrichPending()
        try engine.setTitle("Shopping", of: note.id)

        try engine.setText("", of: note.id)

        #expect(engine.notes.first?.title == "Shopping")
        #expect(engine.notes.first?.summary == nil)
        #expect(engine.notes.first?.tags == [])
    }

    @Test("A text note's words can't be emptied")
    func emptyTextRefused() throws {
        let engine = try makeEngine()
        let note = try engine.capture(text: "Keep me")

        #expect(throws: CaptureError.emptyText) {
            try engine.setText("  ", of: note.id)
        }
        #expect(engine.notes.first?.text == "Keep me")
    }

    @Test("Correcting the transcript enriches the note again from the new words")
    func enrichesCorrectedText() async throws {
        let prompts = Prompts()
        let engine = try makeEngine(
            model: prompts.model, availability: .available, transcribe: { _ in "by the milk" })
        let note = try engine.capture(audio: try makeClip())
        await engine.transcribePending()
        await engine.enrichPending()

        try engine.setText("Buy the oat milk", of: note.id)
        await engine.enrichPending()

        let asked = await prompts.all
        #expect(asked.count == 2)
        #expect(asked.last?.contains("Buy the oat milk") == true)
        #expect(engine.notes.first?.enrichment == .done)
    }
}

@MainActor
private func makeEngine(
    _ storage: Storage = .inMemory,
    model: ScriptedModel = ScriptedModel(.text([])),
    availability: ModelAvailability = .appleIntelligenceOff,
    transcribe: @escaping CairnEngine.Transcriber = { _ in "" }
) throws -> CairnEngine {
    try CairnEngine(
        storage: storage,
        model: model,
        availability: { availability },
        contextBudget: .words(4096),
        transcribe: transcribe
    )
}

@MainActor
private func makeEngine(transcriber: HeldTranscriber) throws -> CairnEngine {
    try makeEngine(transcribe: { _ in await transcriber.words() })
}

/// A transcriber that answers only when the test says so.
private actor HeldTranscriber {
    private var answer: String?
    private var waiting: [CheckedContinuation<String, Never>] = []

    func words() async -> String {
        if let answer { return answer }
        return await withCheckedContinuation { waiting.append($0) }
    }

    func someoneWaiting() async {
        while waiting.isEmpty { await Task.yield() }
    }

    func finish(with words: String) {
        answer = words
        waiting.forEach { $0.resume(returning: words) }
        waiting = []
    }
}

/// Records what Enrichment asked the model.
private actor Prompts {
    private(set) var all: [String] = []

    nonisolated var model: ScriptedModel {
        ScriptedModel(enrichment: { request in
            await self.add(request.prompt)
            return enrichmentJSON()
        })
    }

    func add(_ prompt: String) {
        all.append(prompt)
    }
}

private actor Attempts {
    private var count = 0

    func next() -> Int {
        count += 1
        return count
    }
}

/// A file standing in for a recording; the stand-in transcriber never reads it.
private func makeClip() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appending(path: "clip-\(UUID().uuidString).m4a")
    try Data("not really audio".utf8).write(to: url)
    return url
}
