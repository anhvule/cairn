import CairnCore
import Foundation
import Speech
import Testing

/// Runs the real transcriber on a recorded clip, so it needs a phone: the
/// simulator has no `SpeechTranscriber`.
@MainActor
@Suite("Voice capture on device")
struct VoiceCaptureDeviceTests {
    @Test("A recorded clip is captured and its key phrases transcribed",
          .enabled(if: SpeechTranscriber.isAvailable, "needs an iPhone"),
          .timeLimit(.minutes(5)))
    func fixtureClip() async throws {
        // The clip is in English, whatever the phone is set to.
        let engine = try CairnEngine(
            storage: .inMemory,
            availability: { .appleIntelligenceOff },
            transcribe: {
                try await Transcription.onDevice($0, locale: Locale(identifier: "en_US"))
            }
        )

        let saved = try engine.capture(audio: try fixture())
        await engine.transcribePending()

        let note = try #require(engine.notes.first { $0.id == saved.id })
        #expect(note.transcription == .done)
        let heard = note.text.lowercased()
        for phrase in ["budget review", "thursday", "conference room"] {
            #expect(heard.contains(phrase), "\(phrase) is missing from: \(note.text)")
        }
    }

    private func fixture() throws -> URL {
        #if SWIFT_PACKAGE
        let bundle = Bundle.module
        #else
        let bundle = Bundle(for: BundleToken.self)
        #endif
        return try #require(bundle.url(forResource: "voice-note", withExtension: "m4a"))
    }
}

private final class BundleToken {}
