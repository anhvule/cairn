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
        defaults: UserDefaults? = nil, partBytes: UInt64 = ModelWeightsManager.partBytes
    ) -> (manager: ModelWeightsManager, loader: MLXLanguageModelLoader) {
        transport.inbox = inbox
        let loader = MLXLanguageModelLoader(
            root: models, defaults: defaults ?? UserDefaults(suiteName: UUID().uuidString)!, runsHere: true, evict: {})
        let manager = ModelWeightsManager(
            offerings: offerings ?? [small, other], transport: transport, inbox: inbox, loader: loader,
            freeBytes: { free }, grace: .milliseconds(200),
            partBytes: partBytes, retryDelay: .milliseconds(20))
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
        transport.onEvent?(.failed(offline, model: "small", file: "model.safetensors"))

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
        transport.onEvent?(.failed(URLError(.timedOut), model: "small", file: "model.safetensors"))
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
        transport.onEvent?(.failed(full, model: "small", file: "model.safetensors"))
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

    @Test("A download that failed while Cairn was closed goes on when it is opened")
    func lostWhileClosed() async throws {
        let transport = FakeTransport()
        launch(transport).manager.download(small)
        try transport.deliver("config.json", Self.config, of: "small")
        transport.pending = []

        let (manager, _) = launch(transport)
        await manager.resume()
        #expect(manager.problem(with: small) == nil)
        #expect(transport.pending == ["small/model.safetensors"])
        #expect(manager.state(of: small) == .downloading(received: 2))
        try transport.deliver("model.safetensors", weights(of: small), of: "small")
        try await eventually { manager.state(of: small) == .installed }
    }

    @Test("Opening Cairn doesn't go on with a download that no longer fits")
    func resumeWithoutSpace() async throws {
        let transport = FakeTransport()
        launch(transport).manager.download(small)
        transport.pending = []
        transport.started = []
        let (manager, _) = launch(transport, free: 1_000)
        await manager.resume()
        #expect(transport.started.isEmpty)
        #expect(manager.state(of: small) == .absent)
        #expect(manager.problem(with: small)?.contains("Not enough space") == true)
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

    // MARK: - Parts of a large file

    /// 3,500 bytes, no two stretches alike: parts of 1,000, 1,000, 1,000 and 500.
    private static let mixed = Data((0..<3_500).map { UInt8(truncatingIfNeeded: $0 / 7) })
    private let large = Self.offering("large", weights: Self.mixed)

    private func deliverPart(_ index: Int, from transport: FakeTransport) throws {
        let start = index * 1_000
        try transport.deliver(
            "model.safetensors.part\(index)", Self.mixed[start..<min(start + 1_000, 3_500)], of: "large")
    }

    @Test("A large file comes in parts, three at a time, and is whole when installed")
    func parts() async throws {
        let transport = FakeTransport()
        let (manager, _) = launch(transport, offerings: [large], partBytes: 1_000)
        manager.download(large)
        #expect(transport.started == [
            "large/config.json", "large/model.safetensors.part0", "large/model.safetensors.part1",
        ])
        try deliverPart(1, from: transport)
        #expect(transport.pending.count == 3)
        #expect(manager.state(of: large) == .downloading(received: 1_000))
        try transport.deliver("config.json", Self.config, of: "large")
        for index in [3, 0, 2] { try deliverPart(index, from: transport) }
        #expect(transport.ranges == [
            "large/model.safetensors.part0": "bytes=0-999", "large/model.safetensors.part1": "bytes=1000-1999",
            "large/model.safetensors.part2": "bytes=2000-2999", "large/model.safetensors.part3": "bytes=3000-3499",
        ])
        try await eventually { manager.state(of: large) == .installed }
        let folder = models.appending(path: "large")
        #expect(try Data(contentsOf: folder.appending(path: "model.safetensors")) == Self.mixed)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
            == ["config.json", "model.safetensors"], "nothing else left behind")
    }

    /// What the download extension asks each time a part arrives.
    @Test("While Cairn is closed, the inbox names the next parts, and each of them once")
    func queueWithoutCairn() throws {
        let transport = FakeTransport()
        launch(transport, offerings: [large], partBytes: 1_000).manager.download(large)
        transport.onEvent = nil
        try deliverPart(0, from: transport)
        #expect(try inbox.takeNext(of: "large", running: 3).isEmpty)
        let next = try inbox.takeNext(of: "large", running: 2)
        #expect(next.map(\.name) == ["model.safetensors.part2"])
        #expect(next.first?.request.value(forHTTPHeaderField: "Range") == "bytes=2000-2999")
        // Part 1 has finished too, but iOS hasn't handed it over. It isn't named again.
        #expect(try inbox.takeNext(of: "large", running: 0).map(\.name) == ["model.safetensors.part3"])
        #expect(try inbox.takeNext(of: "large", running: 0).isEmpty)
        inbox.remove("large")
        #expect(try inbox.takeNext(of: "large", running: 0).isEmpty, "cancelled")
    }

    @Test("The catalog's parts cover each file exactly once")
    func catalogParts() {
        for file in ModelWeightsOffering.catalog.flatMap(\.files) {
            let parts = file.parts(of: ModelWeightsManager.partBytes)
            var next: UInt64 = 0
            for part in parts {
                #expect((part.offset ?? 0) == next)
                next = part.end
            }
            #expect(next == file.bytes)
            #expect(Set(parts.map(\.name)).count == parts.count)
        }
    }

    @Test("After a stop, only the parts that hadn't arrived are fetched")
    func goesOnFromTheParts() async throws {
        let transport = FakeTransport()
        let (manager, _) = launch(transport, offerings: [large], partBytes: 1_000)
        manager.download(large)
        try transport.deliver("config.json", Self.config, of: "large")
        for index in 0...2 { try deliverPart(index, from: transport) }
        transport.fail("model.safetensors.part3", URLError(.notConnectedToInternet), of: "large")
        #expect(manager.state(of: large) == .absent)
        #expect(manager.problem(with: large)?.contains("goes on from there") == true)
        try await eventually { manager.canDownload(large) }

        transport.started = []
        manager.download(large)
        #expect(transport.started == ["large/model.safetensors.part3"])
        #expect(manager.state(of: large) == .downloading(received: 3_002))
        try deliverPart(3, from: transport)
        try await eventually { manager.state(of: large) == .installed }
    }

    @Test("Parts whose connection broke are tried again, without stopping the download")
    func retries() async throws {
        let transport = FakeTransport()
        let (manager, _) = launch(transport, offerings: [large], partBytes: 1_000)
        manager.download(large)
        try transport.deliver("config.json", Self.config, of: "large")
        transport.started = []
        // One lost connection, every part under way.
        for index in 0...2 { transport.fail("model.safetensors.part\(index)", URLError(.networkConnectionLost), of: "large") }
        #expect(manager.state(of: large) == .downloading(received: 2))
        await manager.resume()
        try await eventually { transport.started.count == 3 }
        #expect(manager.problem(with: large) == nil)
        for index in 0...3 { try deliverPart(index, from: transport) }
        try await eventually { manager.state(of: large) == .installed }
    }

    @Test("A part that keeps failing stops the download, with the reason")
    func givesUp() async throws {
        let transport = FakeTransport()
        let (manager, _) = launch(transport, offerings: [large], partBytes: 1_000)
        manager.download(large)
        for attempt in 0...ModelWeightsManager.maximumRetries {
            #expect(manager.problem(with: large) == nil, "attempt \(attempt)")
            try await eventually { transport.pending.contains("large/model.safetensors.part0") }
            transport.fail("model.safetensors.part0", URLError(.timedOut), of: "large")
        }
        #expect(manager.problem(with: large)?.contains(URLError(.timedOut).localizedDescription) == true)
        #expect(manager.state(of: large) == .absent)
    }

    @Test("Cancelling before a new try starts nothing")
    func cancelBeforeRetry() async throws {
        let transport = FakeTransport()
        let (manager, _) = launch(transport, offerings: [large], partBytes: 1_000)
        manager.download(large)
        transport.fail("model.safetensors.part0", URLError(.networkConnectionLost), of: "large")
        await manager.cancel(large)
        try await Task.sleep(for: .milliseconds(200))
        #expect(transport.pending.isEmpty)
        #expect(manager.state(of: large) == .absent)
    }

    /// Cairn can be closed at any point while it puts the parts together.
    @Test("Joining that was interrupted goes on without fetching anything again", arguments: [0, 400, 1_000, 1_700, 3_500])
    func joinInterrupted(added: Int) async throws {
        let transport = FakeTransport()
        let manager = launch(transport, offerings: [large], partBytes: 1_000).manager
        try inbox.open("large")
        let folder = inbox.folder(for: "large")
        try Self.config.write(to: folder.appending(path: "config.json"))
        try Self.mixed.prefix(added).write(to: folder.appending(path: "model.safetensors"))
        for index in 0...3 where min((index + 1) * 1_000, 3_500) > added {
            try Self.mixed[(index * 1_000)..<min((index + 1) * 1_000, 3_500)]
                .write(to: folder.appending(path: "model.safetensors.part\(index)"))
        }
        await manager.resume()
        try await eventually { manager.state(of: large) == .installed }
        #expect(transport.started.isEmpty)
        #expect(try Data(contentsOf: models.appending(path: "large/model.safetensors")) == Self.mixed)
    }

    @Test("A part that was added but not yet deleted isn't left in the model", arguments: [1_000, 3_500])
    func leftoverPart(added: Int) async throws {
        let (manager, _) = launch(FakeTransport(), offerings: [large], partBytes: 1_000)
        try inbox.open("large")
        let folder = inbox.folder(for: "large")
        try Self.config.write(to: folder.appending(path: "config.json"))
        try Self.mixed.prefix(added).write(to: folder.appending(path: "model.safetensors"))
        for index in 0...3 where min((index + 1) * 1_000, 3_500) >= added {
            try Self.mixed[(index * 1_000)..<min((index + 1) * 1_000, 3_500)]
                .write(to: folder.appending(path: "model.safetensors.part\(index)"))
        }
        await manager.resume()
        try await eventually { manager.state(of: large) == .installed }
        let installed = models.appending(path: "large")
        #expect(try FileManager.default.contentsOfDirectory(atPath: installed.path).sorted()
            == ["config.json", "model.safetensors"])
        #expect(try Data(contentsOf: installed.appending(path: "model.safetensors")) == Self.mixed)
    }

    @Test("When iOS starts nothing in the background, the parts under way go on and the rest waits")
    func notNow() async throws {
        let transport = FakeTransport()
        let (manager, _) = launch(transport, offerings: [large], partBytes: 1_000)
        manager.download(large)
        transport.isRefusing = true
        try transport.deliver("config.json", Self.config, of: "large")
        // A part that broke is refused as well.
        transport.fail("model.safetensors.part0", URLError(.networkConnectionLost), of: "large")
        try await eventually {
            Set(inbox.queue(of: "large").map(\.name))
                == ["model.safetensors.part0", "model.safetensors.part2", "model.safetensors.part3"]
        }
        #expect(manager.problem(with: large) == nil)
        #expect(transport.pending == ["large/model.safetensors.part1"], "not cancelled")
        try deliverPart(1, from: transport)
        #expect(manager.state(of: large) == .downloading(received: 1_002))

        transport.isRefusing = false
        try await eventually { transport.pending.count == 3 }
        for index in [0, 2, 3] { try deliverPart(index, from: transport) }
        try await eventually { manager.state(of: large) == .installed }
    }

    /// Seen with Background App Refresh off, a few seconds after Cairn leaves the screen.
    @Test("Parts that iOS cancels wait and go on, however often that happens")
    func cancelledByiOS() async throws {
        let transport = FakeTransport()
        let (manager, _) = launch(transport, offerings: [large], partBytes: 1_000)
        manager.download(large)
        try transport.deliver("config.json", Self.config, of: "large")
        for _ in 0...ModelWeightsManager.maximumRetries {
            transport.isRefusing = true
            for name in transport.pending {
                let file = try #require(WeightsInbox.parts(of: name)).file
                transport.fail(file, URLError(.cancelled), of: "large")
            }
            try await Task.sleep(for: .milliseconds(50))
            #expect(manager.problem(with: large) == nil)
            #expect(inbox.queue(of: "large").count == 4)
            transport.isRefusing = false
            try await eventually { transport.pending.count == 3 }
        }
        while let name = transport.pending.sorted().first {
            let file = try #require(WeightsInbox.parts(of: name)).file
            try deliverPart(Int(String(file.last!))!, from: transport)
        }
        try await eventually { manager.state(of: large) == .installed }
    }

    /// Each piece of news reaches the manager in a task of its own.
    @Test("News of a part's progress that comes after its cancellation doesn't hold up the download")
    func lateProgress() async throws {
        let transport = FakeTransport()
        let (manager, _) = launch(transport, offerings: [large], partBytes: 1_000)
        manager.download(large)
        let files = try transport.pending.map { try #require(WeightsInbox.parts(of: $0)).file }
        #expect(files.count == 3)
        for file in files {
            transport.fail(file, URLError(.cancelled), of: "large")
            transport.onEvent?(.received(bytes: 1, model: "large", file: file))
        }
        #expect(transport.pending.isEmpty)
        try await eventually { transport.pending.count == 3 }
    }

    @Test("In the background Cairn doesn't keep asking, and goes on when it is opened")
    func asksOnlyInFront() async throws {
        let transport = FakeTransport()
        let (manager, _) = launch(transport, offerings: [large], partBytes: 1_000)
        manager.download(large)
        transport.isRefusing = true
        // The first cancellation comes just before Cairn leaves, with the next try pending.
        transport.fail("config.json", URLError(.cancelled), of: "large")
        manager.isInFront = false
        for index in 0...1 { transport.fail("model.safetensors.part\(index)", URLError(.cancelled), of: "large") }
        try await Task.sleep(for: .milliseconds(200))
        #expect(transport.refusals == 0)
        #expect(inbox.queue(of: "large").count == 5)
        #expect(manager.state(of: large) == .downloading(received: 0))

        transport.isRefusing = false
        manager.isInFront = true
        await manager.resume()
        #expect(transport.pending.count == 3)
    }

    @Test("Opening Cairn goes on with parts that iOS refused while it was closed")
    func notNowWhileClosed() async throws {
        let transport = FakeTransport()
        launch(transport, offerings: [large], partBytes: 1_000).manager.download(large)
        transport.onEvent = nil
        try transport.deliver("config.json", Self.config, of: "large")
        // What the extension does.
        for part in try inbox.takeNext(of: "large", running: 2) { try inbox.putBack(part, of: "large") }
        #expect(inbox.queue(of: "large").map(\.name) == ["model.safetensors.part2", "model.safetensors.part3"])
        for index in 0...1 { try deliverPart(index, from: transport) }

        let (manager, _) = launch(transport, offerings: [large], partBytes: 1_000)
        await manager.resume()
        #expect(transport.pending == ["large/model.safetensors.part2", "large/model.safetensors.part3"])
    }

    @Test("Parts that the extension received don't count as under way")
    func receivedElsewhere() async throws {
        let transport = FakeTransport()
        let (manager, _) = launch(transport, offerings: [large], partBytes: 1_000)
        manager.download(large)
        let report = transport.onEvent
        transport.onEvent = nil
        for index in 0...1 { try deliverPart(index, from: transport) }
        transport.onEvent = report
        // Late news of a part that is already here.
        transport.onEvent?(.received(bytes: 900, model: "large", file: "model.safetensors.part0"))
        try transport.deliver("config.json", Self.config, of: "large")
        #expect(transport.pending == ["large/model.safetensors.part2", "large/model.safetensors.part3"])
    }

    /// Seen with Background App Refresh off: iOS can't start the extension and keeps the files.
    @Test("Parts that iOS hasn't handed over are fetched last, and not at all once they arrive")
    func handedOverWithTheNext() async throws {
        let transport = FakeTransport()
        launch(transport, offerings: [large], partBytes: 1_000).manager.download(large)
        transport.onEvent = nil
        transport.pending = []
        transport.started = []

        let (manager, _) = launch(transport, offerings: [large], partBytes: 1_000)
        await manager.resume()
        #expect(transport.started == [
            "large/model.safetensors.part2", "large/model.safetensors.part3", "large/config.json",
        ])
        transport.started = []
        // iOS hands the old ones over first.
        for index in 0...2 { try deliverPart(index, from: transport) }
        #expect(transport.started.filter { $0.hasSuffix("part1") }.isEmpty)
        try deliverPart(3, from: transport)
        try transport.deliver("config.json", Self.config, of: "large")
        try await eventually { manager.state(of: large) == .installed }
    }

    /// `leftoverPart` covers a copy that is still there after the parts were put together.
    @Test("A part that is fetched twice does no harm, whether the second copy fails, arrives or is on its way")
    func fetchedTwice() async throws {
        let transport = FakeTransport()
        let (manager, _) = launch(transport, offerings: [large], partBytes: 1_000)
        manager.download(large)
        try deliverPart(0, from: transport)
        transport.fail("model.safetensors.part0", URLError(.notConnectedToInternet), of: "large")
        #expect(manager.problem(with: large) == nil)
        for index in 1...3 { try deliverPart(index, from: transport) }
        transport.pending.insert("large/model.safetensors.part1")
        try transport.deliver("config.json", Self.config, of: "large")
        #expect(manager.state(of: large) == .checking)
        try deliverPart(2, from: transport)
        try await eventually { manager.state(of: large) == .installed }
        #expect(transport.pending.isEmpty, "cancelled, as nobody needs it")
        #expect(try FileManager.default.contentsOfDirectory(atPath: models.appending(path: "large").path).sorted()
            == ["config.json", "model.safetensors"])
    }

    @Test("After a stop, the extension has nothing to go on with")
    func stopEmptiesTheQueue() throws {
        let transport = FakeTransport()
        let (manager, _) = launch(transport, offerings: [large], partBytes: 1_000)
        manager.download(large)
        let part = try #require(inbox.queue(of: "large").first)
        transport.fail("model.safetensors.part0", URLError(.notConnectedToInternet), of: "large")
        #expect(manager.problem(with: large) != nil)
        try inbox.putBack(part, of: "large")
        #expect(try inbox.takeNext(of: "large", running: 0).isEmpty)
    }

    @Test("A part that arrived after it was queued again isn't fetched again")
    func queuedButHere() throws {
        let transport = FakeTransport()
        launch(transport, offerings: [large], partBytes: 1_000).manager.download(large)
        let queue = inbox.queue(of: "large")
        try deliverPart(2, from: transport)
        try inbox.setQueue(queue, of: "large")
        #expect(try inbox.takeNext(of: "large", running: 2).map(\.name) == ["model.safetensors.part3"])
        #expect(inbox.queue(of: "large").isEmpty)
    }

    @Test("Two that take parts at the same time never get the same one")
    func takingTogether() async throws {
        let inbox = inbox
        try inbox.open("large")
        let all = (0..<300).map {
            WeightsPart(name: "part\($0)", downloadURL: URL(string: "https://example.invalid/x")!, bytes: 1, offset: 0)
        }
        try inbox.setQueue(all, of: "large")
        let taken = try await withThrowingTaskGroup(of: [String].self) { group in
            for _ in 0..<4 {
                group.addTask {
                    var names: [String] = []
                    while case let next = try inbox.takeNext(of: "large", running: 2), !next.isEmpty {
                        names += next.map(\.name)
                    }
                    return names
                }
            }
            var all: [String] = []
            for try await names in group { all += names }
            return all
        }
        #expect(taken.count == 300)
        #expect(Set(taken).count == 300)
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
    var ranges: [String: String] = [:]
    var pending: Set<String> = []
    /// As in Low Power Mode, with Cairn in the background.
    var isRefusing = false
    var refusals = 0

    func start(_ file: ModelWeightsOffering.Part, of model: String) throws {
        if isRefusing {
            refusals += 1
            throw ModelWeightsNotNow()
        }
        let name = WeightsInbox.identifier(model: model, file: file.name)
        started.append(name)
        ranges[name] = file.request.value(forHTTPHeaderField: "Range")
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

    func fail(_ file: String, _ error: any Error, of model: String) {
        pending.remove(WeightsInbox.identifier(model: model, file: file))
        onEvent?(.failed(error, model: model, file: file))
    }

    func deliver(_ file: String, _ data: Data, of model: String) throws {
        let name = WeightsInbox.identifier(model: model, file: file)
        pending.remove(name)
        let made = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try data.write(to: made)
        if try inbox?.receive(made, identifier: name) == true { onEvent?(.finished(model: model, file: file)) }
    }
}
