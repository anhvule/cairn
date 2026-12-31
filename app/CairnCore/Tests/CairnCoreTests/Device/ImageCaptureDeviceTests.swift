import CairnCore
import Foundation
import Testing

#if !targetEnvironment(simulator)
/// Runs real Vision OCR on a document image; meaningful on a physical iPhone.
@MainActor
@Suite("Photo capture on device")
struct ImageCaptureDeviceTests {
    @Test("A fixture document's key phrases are read after capture", .timeLimit(.minutes(2)))
    func fixtureDocument() async throws {
        let engine = try CairnEngine(
            storage: .inMemory,
            availability: { .appleIntelligenceOff },
            recognize: OCR.onDevice
        )

        let saved = try engine.capture(image: try fixture())
        await engine.recognizePending()

        let note = try #require(engine.notes.first { $0.id == saved.id })
        #expect(note.ocr == .done)
        let read = note.text.lowercased()
        for phrase in ["quarterly budget", "infrastructure spend"] {
            #expect(read.contains(phrase), "\(phrase) is missing from: \(note.text)")
        }
    }

    private func fixture() throws -> URL {
        #if SWIFT_PACKAGE
        let bundle = Bundle.module
        #else
        let bundle = Bundle(for: BundleToken.self)
        #endif
        return try #require(bundle.url(forResource: "fixture-document", withExtension: "png"))
    }
}

private final class BundleToken {}
#endif