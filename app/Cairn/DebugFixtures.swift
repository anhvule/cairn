#if DEBUG
import AVFAudio
import CairnCore
import FoundationModels
import UIKit

/// Lets a UI test or a network trace run without the person's notes:
///
///     -cairn-store memory         # a store that is gone when the app quits
///     -cairn-seed-notes YES       # made-up text, voice and photo notes; memory store only
///     -cairn-scripted-model YES   # fixed replies, a few words at a time
enum DebugFixtures {
    static var usesMemoryStore: Bool {
        UserDefaults.standard.string(forKey: "cairn-store") == "memory"
    }

    static var scriptedModel: (any LanguageModel)? {
        UserDefaults.standard.bool(forKey: "cairn-scripted-model") ? PacedModel() : nil
    }

    @MainActor
    static func seed(_ engine: CairnEngine) throws {
        guard usesMemoryStore, UserDefaults.standard.bool(forKey: "cairn-seed-notes") else { return }
        try engine.capture(image: makePhoto())
        try engine.capture(audio: makeSilence())
        let note = try engine.capture(
            text: "The boiler service is booked for Thursday morning. Leave the side gate unlocked and move the bikes.")
        try engine.setTitle("Boiler service on Thursday", of: note.id)
        try engine.setSummary("The boiler is serviced on Thursday; the gate must be open.", of: note.id)
        try engine.setTags(["house", "appointments"], of: note.id)
    }

    private static func makePhoto() throws -> URL {
        let size = CGSize(width: 900, height: 600)
        let image = UIGraphicsImageRenderer(size: size).jpegData(withCompressionQuality: 0.9) { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            ("Library card\nBooks due 14 March" as NSString).draw(
                at: CGPoint(x: 60, y: 200),
                withAttributes: [.font: UIFont.systemFont(ofSize: 72), .foregroundColor: UIColor.black])
        }
        let url = URL.temporaryDirectory.appending(path: "seed-photo.jpg")
        try image.write(to: url)
        return url
    }

    private static func makeSilence() throws -> URL {
        let url = URL.temporaryDirectory.appending(path: "seed-voice.wav")
        let format = AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1)!
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 32_000)!
        buffer.frameLength = 32_000
        try AVAudioFile(forWriting: url, settings: format.settings).write(from: buffer)
        return url
    }
}

/// Stands in for the on-device model where there is none, slowly enough for a
/// test to look at the screen while the answer is still arriving.
private struct PacedModel: LanguageModel {
    var capabilities: LanguageModelCapabilities { .init([.guidedGeneration, .toolCalling]) }
    var executorConfiguration: Executor.Configuration { .init() }

    struct Executor: LanguageModelExecutor {
        struct Configuration: Hashable, Sendable {}
        init(configuration: Configuration) {}

        func respond(
            to request: LanguageModelExecutorGenerationRequest,
            model: PacedModel,
            streamingInto channel: LanguageModelExecutorGenerationChannel
        ) async throws {
            if request.schema != nil {
                let json = #"{"title":"A made-up title","tags":["example"],"summary":"A made-up summary."}"#
                await channel.send(.response(action: .appendText(json, tokenCount: 1)))
                return
            }
            let reply = "The boiler service is on Thursday morning. Leave the side gate unlocked, and move the bikes first."
            for word in reply.split(separator: " ") {
                try await Task.sleep(for: .milliseconds(300))
                await channel.send(.response(action: .appendText("\(word) ", tokenCount: 1)))
            }
        }
    }
}
#endif
