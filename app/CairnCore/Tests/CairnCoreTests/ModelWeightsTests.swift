@testable import CairnCore
import CryptoKit
import Foundation
import Testing
import WeightsInbox

/// Real files in folders of the test's own; only the network is made up.
@MainActor
@Suite("Model weights")
struct ModelWeightsTests {
    private let folder = URL.temporaryDirectory
        .appending(path: "weights-\(UUID().uuidString)", directoryHint: .isDirectory)
    private let small = Self.offering("small", weights: Data(repeating: 1, count: 4_000))
    private let other = Self.offering("other", weights: Data(repeating: 2, count: 5_000))

    private var inbox: WeightsInbox { WeightsInbox(root: folder.appending(path: "inbox")) }
    private var models: URL { folder.appending(path: "models", directoryHint: .isDirectory) }

    private static let config = Data("{}".utf8)

    private static func offering(_ id: String, weights: Data) -> ModelWeightsOffering {
        ModelWeightsOffering(id: id, displayName: id, files: [
            file("config.json", config), file("model.safetensors", weights),
        ])
    }

    private static func file(_ name: String, _ data: Data) -> ModelWeightsOffering.File {
        .init(
            name: name, downloadURL: URL(string: "https://example.invalid/\(name)")!, bytes: UInt64(data.count),
            sha256: SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined())
    }

    /// A manager as after a launch: it knows only what is on disk and in `transport`.
    private func launch(
        _ transport: FakeTransport, offerings: [ModelWeightsOffering]? = nil, free: UInt64? = nil,
        defaults: UserDefaults? = nil
    ) -> (manager: ModelWeightsManager, loader: MLXLanguageModelLoader) {
        transport.inbox = inbox
        let loader = MLXLanguageModelLoader(
            root: models, defaults: defaults ?? UserDefaults(suiteName: UUID().uuidString)!, runsHere: true, evict: {})
        let manager = ModelWeightsManager(
            offerings: offerings ?? [small, other], transport: transport, inbox: inbox, loader: loader,
            freeBytes: { free }, grace: .milliseconds(200))
        return (manager, loader)
    }

    private func weights(of offering: ModelWeightsOffering) -> Data {
        Data(repeating: offering.id == "small" ? 1 : 2, count: Int(offering.files[1].bytes))
    }

    private func deliver(_ offering: ModelWeightsOffering, from transport: FakeTransport) throws {
        try transport.deliver("config.json", Self.config, of: offering.id)
        try transport.deliver("model.safetensors", weights(of: offering), of: offering.id)
    }

    @Test("Each model in the catalog names files at a fixed commit, with their size and hash")
    func catalog() throws {
        let catalog = ModelWeightsOffering.catalog
        #expect(catalog.map(\.id) == ["qwen3-1.7b-4bit", "qwen3-1.7b-8bit"])
        for model in catalog {
            #expect(Set(model.files.map(\.name))
                == ["config.json", "tokenizer.json", "tokenizer_config.json", "model.safetensors"])
            for file in model.files {
                let address = file.downloadURL.absoluteString
                #expect(address.wholeMatch(
                    of: /https:\/\/huggingface\.co\/mlx-community\/[^\/]+\/resolve\/[0-9a-f]{40}\/[^\/]+/) != nil)
                #expect(file.downloadURL.lastPathComponent == file.name)
                #expect(file.sha256.wholeMatch(of: /[0-9a-f]{64}/) != nil)
            }
        }
        let four = try #require(catalog.first)
        #expect(four.downloadBytes == 937 + 9_706 + 11_422_654 + 968_080_210)
        // What the loader asks for before it loads the same file.
        #expect(four.estimatedMemoryBytes == 968_080_210 + ModelMemoryPolicy.loadHeadroomBytes)
    }

    @Test("A download shows its progress, and the checked model is then used")
    func download() async throws {
        let transport = FakeTransport()
        let (manager, loader) = launch(transport)
        #expect(manager.state(of: small) == .absent)

        manager.download(small)
        #expect(manager.state(of: small) == .downloading(received: 0))
        #expect(transport.started == ["small/config.json", "small/model.safetensors"])
        #expect(!manager.canDownload(other), "one at a time")
        transport.onEvent?(.received(bytes: 1_000, model: "small", file: "model.safetensors"))
        #expect(manager.state(of: small) == .downloading(received: 1_000))
        try transport.deliver("config.json", Self.config, of: "small")
        #expect(manager.state(of: small) == .downloading(received: 1_002))
        #expect(loader.availability == .mlxWeightsMissing, "half a model is none")

        try transport.deliver("model.safetensors", weights(of: small), of: "small")
        #expect(manager.state(of: small) == .checking)
        try await eventually { manager.state(of: small) == .installed }
        #expect(manager.inUse == "small")
        #expect(loader.availability == .available)
        #expect(try Data(contentsOf: models.appending(path: "small/model.safetensors")) == weights(of: small))
        #expect(inbox.models.isEmpty)
        let values = try models.appending(path: "small").resourceValues(forKeys: [.isExcludedFromBackupKey])
        #expect(values.isExcludedFromBackup == true)
    }

    @Test("Files with the right size and other content are deleted, not installed")
    func wrongContent() async throws {
        let transport = FakeTransport()
        let (manager, loader) = launch(transport)
        manager.download(small)
        try transport.deliver("config.json", Self.config, of: "small")
        try transport.deliver("model.safetensors", Data(repeating: 9, count: 4_000), of: "small")
        try await eventually { manager.problem(with: small) != nil }

        #expect(manager.state(of: small) == .absent)
        #expect(loader.availability == .mlxWeightsMissing)
        #expect(inbox.models.isEmpty)
        #expect(manager.canDownload(small))
    }

    @Test("A model too large for this device can't be downloaded or used, and the reason is given")
    func tooLarge() throws {
        let huge = ModelWeightsOffering(id: "huge", displayName: "huge", files: [
            .init(name: "model.safetensors", downloadURL: URL(string: "https://example.invalid/huge")!,
                  bytes: ModelMemoryPolicy.maximumEstimatedModelMemory, sha256: ""),
        ])
        let transport = FakeTransport()
        let (manager, loader) = launch(transport, offerings: [small, huge])
        #expect(manager.blockReason(for: huge)?.contains("45%") == true)
        // The same figure as the one shown above it.
        #expect(manager.blockReason(for: huge)?.contains(ModelMemoryPolicy.format(huge.estimatedMemoryBytes)) == true)
        #expect(!manager.canDownload(huge))
        manager.download(huge)
        #expect(transport.started.isEmpty)
        #expect(manager.blockReason(for: small) == nil)

        // Copied from a Mac, past the download.
        for id in ["huge", "a-first"] { try install(id) }
        let again = launch(FakeTransport(), offerings: [small, huge]).manager
        again.use(huge)
        #expect(again.inUse == "a-first")
        _ = loader
    }

    @Test("The safe share of memory is 45% of what the device has")
    func memoryPolicy() {
        let budget = ModelMemoryPolicy.maximumEstimatedModelMemory
        #expect(ModelMemoryPolicy.fitsDevice(estimatedMemoryBytes: budget))
        #expect(!ModelMemoryPolicy.fitsDevice(estimatedMemoryBytes: budget + 1))
    }

    @Test("Cancelling removes what had arrived, and a file that arrives later isn't kept")
    func cancel() async throws {
        let transport = FakeTransport()
        let (manager, _) = launch(transport)
        manager.download(small)
        try transport.deliver("config.json", Self.config, of: "small")
        await manager.cancel(small)

        #expect(manager.state(of: small) == .absent)
        #expect(manager.problem(with: small) == nil)
        #expect(transport.pending.isEmpty)
        #expect(inbox.models.isEmpty)
        try transport.deliver("model.safetensors", weights(of: small), of: "small")
        #expect(manager.state(of: small) == .absent)
        #expect(inbox.models.isEmpty)

        manager.download(small)
        #expect(transport.pending.count == 2)
    }

    @Test("Cancelling while the files are being checked installs nothing")
    func cancelWhileChecking() async throws {
        let transport = FakeTransport()
        let (manager, loader) = launch(transport)
        manager.download(small)
        try deliver(small, from: transport)
        #expect(manager.state(of: small) == .checking)
        await manager.cancel(small)
        try await Task.sleep(for: .milliseconds(300))
        #expect(manager.state(of: small) == .absent)
        #expect(loader.availability == .mlxWeightsMissing)
    }

    @Test("A failed download says why, and the next try fetches only what is missing")
    func failure() async throws {
        let transport = FakeTransport()
        let (manager, _) = launch(transport)
        manager.download(small)
        try transport.deliver("config.json", Self.config, of: "small")
        let offline = URLError(.notConnectedToInternet)
        transport.onEvent?(.failed(offline, model: "small"))

        #expect(manager.state(of: small) == .absent)
        #expect(manager.problem(with: small)?.contains(offline.localizedDescription) == true)
        #expect(!manager.canDownload(small), "iOS is still cancelling the rest")
        try await eventually { manager.canDownload(small) }
        #expect(transport.pending.isEmpty)

        transport.started = []
        manager.download(small)
        #expect(manager.problem(with: small) == nil)
        #expect(transport.started == ["small/model.safetensors"])
        try transport.deliver("model.safetensors", weights(of: small), of: "small")
        try await eventually { manager.state(of: small) == .installed }
    }

    @Test("A download that stopped can be given up, with its files")
    func discard() async throws {
        let transport = FakeTransport()
        let (manager, _) = launch(transport)
        manager.download(small)
        try transport.deliver("config.json", Self.config, of: "small")
        transport.onEvent?(.failed(URLError(.timedOut), model: "small"))
        await manager.cancel(small)
        #expect(manager.problem(with: small) == nil)
        #expect(inbox.models.isEmpty)
    }

    @Test("Without room for the files and some to spare, nothing is started")
    func diskFullBefore() {
        let needed = small.downloadBytes + ModelWeightsManager.reservedBytes
        for (free, starts) in [(needed - 1, false), (needed, true)] {
            let transport = FakeTransport()
            let (manager, _) = launch(transport, free: free)
            manager.download(small)
            #expect(transport.started.isEmpty != starts)
            #expect((manager.problem(with: small)?.contains("Not enough space") == true) != starts)
        }
    }

    @Test("A disk that fills up midway is named as the reason")
    func diskFullMidway() {
        let transport = FakeTransport()
        let (manager, _) = launch(transport)
        manager.download(small)
        // As URLSession reports it.
        let full = NSError(domain: NSURLErrorDomain, code: NSURLErrorCannotWriteToFile, userInfo: [
            NSUnderlyingErrorKey: NSError(domain: NSPOSIXErrorDomain, code: Int(ENOSPC)),
        ])
        transport.onEvent?(.failed(full, model: "small"))
        #expect(manager.problem(with: small)?.contains("ran out of space") == true)
    }

    @Test("After a relaunch midway, the progress is back and the download ends normally")
    func relaunchMidway() async throws {
        let transport = FakeTransport()
        launch(transport).manager.download(small)
        try transport.deliver("config.json", Self.config, of: "small")

        let (manager, _) = launch(transport)
        #expect(manager.state(of: small) == .absent)
        await manager.resume()
        #expect(manager.state(of: small) == .downloading(received: 2))
        #expect(!manager.canDownload(other))
        transport.onEvent?(.received(bytes: 500, model: "small", file: "model.safetensors"))
        #expect(manager.state(of: small) == .downloading(received: 502))
        try transport.deliver("model.safetensors", weights(of: small), of: "small")
        try await eventually { manager.state(of: small) == .installed }
    }

    @Test("Files that finished while Cairn was closed are checked and installed on the next launch")
    func finishedWhileClosed() async throws {
        let transport = FakeTransport()
        launch(transport).manager.download(small)
        transport.onEvent = nil
        try deliver(small, from: transport)

        let (manager, _) = launch(transport)
        await manager.resume()
        try await eventually { manager.state(of: small) == .installed }
    }

    @Test("A download that failed while Cairn was closed is reported, and can go on")
    func lostWhileClosed() async throws {
        let transport = FakeTransport()
        launch(transport).manager.download(small)
        try transport.deliver("config.json", Self.config, of: "small")
        transport.pending = []

        let (manager, _) = launch(transport)
        await manager.resume()
        #expect(manager.state(of: small) == .absent)
        #expect(manager.problem(with: small)?.contains("stopped") == true)
        try await eventually { manager.canDownload(small) }
        transport.started = []
        manager.download(small)
        #expect(transport.started == ["small/model.safetensors"])
    }

    @Test("A file that iOS has finished but not yet handed over isn't taken for lost")
    func handedOverLate() async throws {
        let transport = FakeTransport()
        launch(transport).manager.download(small)
        try transport.deliver("config.json", Self.config, of: "small")
        transport.pending = []

        let (manager, _) = launch(transport)
        let resuming = Task { await manager.resume() }
        try await Task.sleep(for: .milliseconds(50))
        #expect(manager.state(of: small) == .downloading(received: 2))
        try transport.deliver("model.safetensors", weights(of: small), of: "small")
        await resuming.value
        try await eventually { manager.state(of: small) == .installed }
        #expect(manager.problem(with: small) == nil)
    }

    @Test("A second model waits to be chosen, and the choice survives a relaunch")
    func secondModel() async throws {
        let transport = FakeTransport()
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let (manager, loader) = launch(transport, defaults: defaults)
        for offering in [small, other] {
            manager.download(offering)
            try deliver(offering, from: transport)
            try await eventually { manager.state(of: offering) == .installed }
            manager.use(small)
        }
        #expect(manager.inUse == "small")
        manager.use(other)
        #expect(loader.directory?.lastPathComponent == "other")
        #expect(launch(transport, defaults: defaults).manager.inUse == "other")
    }

    @Test("Deleting frees the size of the files, and tells whether the model was in use")
    func delete() async throws {
        let transport = FakeTransport()
        let (manager, loader) = launch(transport)
        for offering in [small, other] {
            manager.download(offering)
            try deliver(offering, from: transport)
            try await eventually { manager.state(of: offering) == .installed }
        }
        manager.use(small)
        #expect(!manager.delete(other))
        #expect(manager.lastFreedBytes == other.downloadBytes)
        #expect(manager.inUse == "small")

        #expect(manager.delete(small))
        #expect(manager.lastFreedBytes == small.downloadBytes)
        #expect(manager.state(of: small) == .absent)
        #expect(manager.inUse == nil)
        #expect(loader.availability == .mlxWeightsMissing)
        #expect(!FileManager.default.fileExists(atPath: models.appending(path: "small").path))
        #expect(manager.canDownload(small))
    }

    @Test("Without the app group, downloading says what is wrong")
    func noAppGroup() {
        let transport = FakeTransport()
        let manager = ModelWeightsManager(
            offerings: [small], transport: transport, inbox: nil,
            loader: MLXLanguageModelLoader(root: models, runsHere: true))
        manager.download(small)
        #expect(manager.problem(with: small)?.contains("app group") == true)
        #expect(transport.started.isEmpty)
    }

    @Test("The inbox takes only files it waits for, and none that would leave it")
    func inboxNames() throws {
        for name in ["", "a", "a/", "/a", "../a", "a/..", "a/b/c", "a/.hidden"] {
            #expect(WeightsInbox.parts(of: name) == nil, "\(name)")
        }
        let file = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try Data([1]).write(to: file)
        #expect(try !inbox.receive(file, identifier: "small/config.json"))
        try inbox.open("small")
        #expect(try inbox.receive(file, identifier: "small/config.json"))
        #expect(!FileManager.default.fileExists(atPath: file.path), "moved, not copied")
    }

    private func install(_ id: String) throws {
        let place = models.appending(path: id, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
        for name in ["config.json", "model.safetensors"] { try Data([1]).write(to: place.appending(path: name)) }
    }
}

/// Plays iOS: the test says which files arrive, and when.
@MainActor
private final class FakeTransport: ModelWeightsTransport {
    var onEvent: ((ModelWeightsEvent) -> Void)?
    var inbox: WeightsInbox?
    var started: [String] = []
    var pending: Set<String> = []

    func start(_ file: ModelWeightsOffering.File, of model: String) throws {
        let name = WeightsInbox.identifier(model: model, file: file.name)
        started.append(name)
        // What Background Assets does with one that is already on its way.
        guard pending.insert(name).inserted else { throw CocoaError(.featureUnsupported) }
    }

    func pendingFiles(of model: String) async throws -> Set<String> {
        Set(pending.compactMap(WeightsInbox.parts).filter { $0.model == model }.map(\.file))
    }

    func cancel(_ model: String) async {
        try? await Task.sleep(for: .milliseconds(20))
        pending = pending.filter { WeightsInbox.parts(of: $0)?.model != model }
    }

    func deliver(_ file: String, _ data: Data, of model: String) throws {
        let name = WeightsInbox.identifier(model: model, file: file)
        pending.remove(name)
        let made = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try data.write(to: made)
        if try inbox?.receive(made, identifier: name) == true { onEvent?(.finished(model: model, file: file)) }
    }
}
