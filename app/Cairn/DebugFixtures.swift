#if DEBUG
import AVFAudio
import CairnCore
import CryptoKit
import FoundationModels
import UIKit
import WeightsInbox

/// Lets a UI test or a network trace run without the person's notes:
///
///     -cairn-store memory         # a store that is gone when the app quits
///     -cairn-seed-notes YES       # made-up text, voice and photo notes; memory store only
///     -cairn-scripted-model YES   # fixed replies, a few words at a time
///     -cairn-weights-fixture YES  # made-up models, in a folder of their own; no network
enum DebugFixtures {
    static var usesMemoryStore: Bool {
        UserDefaults.standard.string(forKey: "cairn-store") == "memory"
    }

    static var scriptedModel: (any LanguageModel)? {
        UserDefaults.standard.bool(forKey: "cairn-scripted-model") ? PacedModel() : nil
    }

    /// Two small models, and one that is too large for any iPhone.
    @MainActor
    static var modelWeights: ModelWeightsManager? {
        guard UserDefaults.standard.bool(forKey: "cairn-weights-fixture") else { return nil }
        let root = URL.temporaryDirectory.appending(path: "weights-\(UUID().uuidString)", directoryHint: .isDirectory)
        let inbox = WeightsInbox(root: root.appending(path: "inbox"))
        let suite = "cairn-weights-fixture"
        UserDefaults.standard.removePersistentDomain(forName: suite)
        func model(_ id: String, _ name: String, weightBytes: UInt64) -> ModelWeightsOffering {
            ModelWeightsOffering(id: id, displayName: name, files: [
                ("config.json", 1_000), ("model.safetensors", weightBytes),
            ].map { file, bytes in
                let hash = bytes > 1_000_000_000 ? "" : SHA256.hash(data: Data(count: Int(bytes)))
                    .map { String(format: "%02x", $0) }.joined()
                return .init(
                    name: file, downloadURL: URL(string: "https://example.invalid/\(file)")!,
                    bytes: bytes, sha256: hash)
            })
        }
        return ModelWeightsManager(
            offerings: [
                model("made-up-a", "Made-up model A", weightBytes: 5_000_000),
                model("made-up-b", "Made-up model B", weightBytes: 6_000_000),
                model("made-up-large", "Made-up large model", weightBytes: 200_000_000_000),
            ],
            transport: PacedTransport(inbox: inbox), inbox: inbox,
            loader: MLXLanguageModelLoader(
                root: root.appending(path: "models", directoryHint: .isDirectory),
                defaults: UserDefaults(suiteName: suite)!))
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

/// Makes files of zeros over about five seconds, instead of downloading any.
@MainActor
private final class PacedTransport: ModelWeightsTransport {
    var onEvent: ((ModelWeightsEvent) -> Void)?
    private let inbox: WeightsInbox
    private var running: [String: Task<Void, Never>] = [:]

    init(inbox: WeightsInbox) { self.inbox = inbox }

    func start(_ file: ModelWeightsOffering.Part, of model: String) throws {
        let identifier = WeightsInbox.identifier(model: model, file: file.name)
        running[identifier] = Task {
            for step in 1...20 {
                try? await Task.sleep(for: .milliseconds(250))
                guard !Task.isCancelled else { return }
                onEvent?(.received(bytes: file.bytes * UInt64(step) / 20, model: model, file: file.name))
            }
            running[identifier] = nil
            do {
                let made = URL.temporaryDirectory.appending(path: UUID().uuidString)
                try Data(count: Int(file.bytes)).write(to: made)
                try inbox.receive(made, identifier: identifier)
                onEvent?(.finished(model: model, file: file.name))
            } catch {
                onEvent?(.failed(error, model: model, file: file.name))
            }
        }
    }

    func pendingFiles(of model: String) async throws -> Set<String> {
        Set(running.keys.compactMap(WeightsInbox.parts).filter { $0.model == model }.map(\.file))
    }

    func cancel(_ model: String) async {
        for (identifier, task) in running where WeightsInbox.parts(of: identifier)?.model == model {
            task.cancel()
            running[identifier] = nil
        }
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
