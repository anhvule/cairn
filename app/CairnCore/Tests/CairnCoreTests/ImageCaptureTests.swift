import CairnCore
import Foundation
import Testing

/// Photo capture through CairnCore's public API. Text comes from a stand-in
/// recognizer; real Vision OCR is tested on a phone in `Device/`.
@MainActor
@Suite("Photo capture")
struct ImageCaptureTests {
    @Test("A photo note is saved and listed while OCR is still running")
    func savedBeforeOCR() async throws {
        let recognizer = HeldRecognizer()
        let engine = try makeEngine(recognizer: recognizer)

        let note = try engine.capture(image: try makeImage())

        #expect(note.ocr == .pending)
        #expect(note.text.isEmpty)
        #expect(engine.notes == [note])

        await recognizer.finish(with: " Quarterly budget review ")
        await engine.recognizePending()

        #expect(engine.notes.first?.text == "Quarterly budget review")
        #expect(engine.notes.first?.ocr == .done)
    }

    @Test("The image is kept after the original is deleted")
    func imageKept() async throws {
        let url = temporaryDirectory().appending(path: "Cairn.store")
        let image = try makeImage()
        let bytes = try Data(contentsOf: image)
        do {
            let engine = try makeEngine(.file(url), recognize: { _ in "hello" })
            try engine.capture(image: image)
            await engine.recognizePending()
        }
        try FileManager.default.removeItem(at: image)

        let reopened = try makeEngine(.file(url))
        let kept = try #require(reopened.notes.first?.imageURL)
        #expect(kept.pathExtension == "jpg")
        #expect(try Data(contentsOf: kept) == bytes)
    }

    @Test("A correction is kept and blocks another OCR pass")
    func correction() async throws {
        let url = temporaryDirectory().appending(path: "Cairn.store")
        do {
            let engine = try makeEngine(.file(url), recognize: { _ in "wrong words" })
            let note = try engine.capture(image: try makeImage())
            await engine.recognizePending()

            try engine.setText("Right words", of: note.id)
            try engine.retryOCR(of: note.id)
            await engine.recognizePending()

            #expect(engine.notes.first?.text == "Right words")
        }

        let reopened = try makeEngine(.file(url))
        #expect(reopened.notes.first?.text == "Right words")
        #expect(reopened.notes.first?.isTextEdited == true)
    }

    @Test("A note still waiting when the app closed is read at the next launch")
    func resumesAtLaunch() async throws {
        let url = temporaryDirectory().appending(path: "Cairn.store")
        do {
            let engine = try makeEngine(.file(url), recognize: { _ in "unused" })
            try engine.capture(image: try makeImage())
            #expect(engine.notes.first?.ocr == .pending)
        }

        let reopened = try makeEngine(.file(url), recognize: { _ in "caught up" })
        await reopened.recognizePending()

        #expect(reopened.notes.first?.text == "caught up")
    }

    @Test("Blank OCR is recorded and never enriched")
    func noText() async throws {
        let prompts = Prompts()
        let engine = try makeEngine(
            model: prompts.model, availability: .available, recognize: { _ in " " })

        try engine.capture(image: try makeImage())
        await engine.recognizePending()
        await engine.enrichPending()

        #expect(engine.notes.first?.ocr == .noText)
        #expect(await prompts.all.isEmpty)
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
}

@MainActor
private func makeEngine(
    _ storage: Storage = .inMemory,
    model: ScriptedModel = ScriptedModel(.text([])),
    availability: ModelAvailability = .appleIntelligenceOff,
    recognize: @escaping CairnEngine.Recognizer = { _ in "" }
) throws -> CairnEngine {
    try CairnEngine(
        storage: storage,
        model: model,
        availability: { availability },
        contextBudget: .words(4096),
        recognize: recognize
    )
}

@MainActor
private func makeEngine(recognizer: HeldRecognizer) throws -> CairnEngine {
    try makeEngine(recognize: { _ in await recognizer.words() })
}

private actor HeldRecognizer {
    private var answer: String?
    private var waiting: [CheckedContinuation<String, Never>] = []

    func words() async -> String {
        if let answer { return answer }
        return await withCheckedContinuation { waiting.append($0) }
    }

    func finish(with words: String) {
        answer = words
        waiting.forEach { $0.resume(returning: words) }
        waiting = []
    }
}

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

private func makeImage() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appending(path: "img-\(UUID().uuidString).jpg")
    try Data("not really an image".utf8).write(to: url)
    return url
}