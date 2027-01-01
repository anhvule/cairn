import Foundation
import Observation
import WeightsInbox

/// Downloads, checks, installs and deletes the open models' files
/// ([#19](https://github.com/anhvule/cairn/issues/19)).
///
/// What is on disk decides what is going on: a folder in the inbox is a download
/// somebody wants, and a folder in `Documents/models` is an installed model. So
/// it finds its place again after a relaunch.
@MainActor
@Observable
public final class ModelWeightsManager {
    public enum State: Equatable, Sendable {
        case absent
        case downloading(received: UInt64)
        /// Everything is here; its size and SHA-256 are being compared.
        case checking
        case installed
    }

    public let offerings: [ModelWeightsOffering]
    /// The model the MLX backend uses when it is chosen.
    public private(set) var inUse: ModelWeightsOffering.ID?
    /// How much the last deletion freed.
    public private(set) var lastFreedBytes: UInt64?
    /// False while Cairn is in the background. The app keeps this up to date, and
    /// calls `resume()` after each return.
    @ObservationIgnored public var isInFront = true
    private var states: [ModelWeightsOffering.ID: State] = [:]
    private var problems: [ModelWeightsOffering.ID: String] = [:]
    /// Downloads that stopped and that iOS hasn't finished cancelling.
    private var stopping: Set<ModelWeightsOffering.ID> = []

    /// Bytes of each unfinished part so far.
    @ObservationIgnored private var received: [ModelWeightsOffering.ID: [String: UInt64]] = [:]
    @ObservationIgnored private let transport: any ModelWeightsTransport
    /// `nil` when the app was signed without its app group.
    @ObservationIgnored private let inbox: WeightsInbox?
    @ObservationIgnored private let loader: MLXLanguageModelLoader
    @ObservationIgnored private let freeBytes: () -> UInt64?
    @ObservationIgnored private let grace: Duration
    @ObservationIgnored private let partBytes: UInt64
    @ObservationIgnored private let retryDelay: Duration
    /// Parts that iOS is fetching.
    @ObservationIgnored private var underWay: [ModelWeightsOffering.ID: Set<String>] = [:]
    /// Parts that failed and are about to be tried again.
    @ObservationIgnored private var retrying: [ModelWeightsOffering.ID: Set<String>] = [:]
    /// How often each part has failed. One broken connection can fail several.
    @ObservationIgnored private var failures: [ModelWeightsOffering.ID: [String: Int]] = [:]
    @ObservationIgnored private var installing: [ModelWeightsOffering.ID: Task<Void, Never>] = [:]
    /// Downloads for which iOS starts nothing at the moment.
    @ObservationIgnored private var waiting: Set<ModelWeightsOffering.ID> = []
    @ObservationIgnored private var isResuming = false

    /// Left free for the rest of the phone, notes included.
    static let reservedBytes: UInt64 = 500_000_000
    /// A download that breaks off loses at most the parts under way, which are
    /// `WeightsPart.atOnce`.
    public static let partBytes: UInt64 = 32_000_000
    /// How often Cairn tries a part again by itself.
    static let maximumRetries = 5

    public init(
        offerings: [ModelWeightsOffering] = ModelWeightsOffering.catalog,
        transport: any ModelWeightsTransport,
        inbox: WeightsInbox?,
        loader: MLXLanguageModelLoader = .shared,
        freeBytes: @escaping () -> UInt64? = ModelWeightsManager.freeBytes,
        grace: Duration = .seconds(1),
        partBytes: UInt64 = ModelWeightsManager.partBytes,
        retryDelay: Duration = .seconds(3)
    ) {
        self.offerings = offerings
        self.transport = transport
        self.inbox = inbox
        self.loader = loader
        self.freeBytes = freeBytes
        self.grace = grace
        self.partBytes = partBytes
        self.retryDelay = retryDelay
        transport.onEvent = { [weak self] in self?.handle($0) }
        refreshInstalled()
    }

    public nonisolated static func freeBytes() -> UInt64? {
        let values = try? URL.documentsDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return values?.volumeAvailableCapacityForImportantUsage.map { UInt64(max(0, $0)) }
    }

    public func state(of offering: ModelWeightsOffering) -> State { states[offering.id] ?? .absent }

    /// Why the last attempt stopped, to show beside the model.
    public func problem(with offering: ModelWeightsOffering) -> String? { problems[offering.id] }

    /// Why this model can't be downloaded or used on this device.
    public func blockReason(for offering: ModelWeightsOffering) -> String? {
        ModelMemoryPolicy.blockReason(estimatedMemoryBytes: offering.estimatedMemoryBytes)
    }

    /// One download at a time.
    public func canDownload(_ offering: ModelWeightsOffering) -> Bool {
        state(of: offering) == .absent && blockReason(for: offering) == nil
            && stopping.isEmpty && !states.values.contains { $0 != .absent && $0 != .installed }
    }

    // MARK: - Downloading

    /// Starts the download, or goes on with one that stopped: parts that are
    /// already here are kept.
    public func download(_ offering: ModelWeightsOffering) {
        guard canDownload(offering) else { return }
        problems[offering.id] = nil
        lastFreedBytes = nil
        guard let inbox else {
            problems[offering.id] = "This copy of Cairn can't download models: it was signed without its app group."
            return
        }
        let missing = missingParts(of: offering, in: inbox)
        if let reason = spaceProblem(for: missing) {
            problems[offering.id] = reason
            return
        }
        do {
            try inbox.open(offering.id)
            received[offering.id] = [:]
            failures[offering.id] = nil
            underWay[offering.id] = []
            try inbox.setQueue(missing, of: offering.id)
            publishProgress(of: offering)
            if missing.isEmpty { install(offering, from: inbox) } else { startNext(of: offering) }
        } catch {
            stop(offering, because: error)
        }
    }

    /// Keeps a few parts under way. While Cairn is closed, its download extension
    /// does this.
    private func startNext(of offering: ModelWeightsOffering) {
        guard let inbox else { return }
        // Not a part that has arrived: the extension may have taken it, unseen from here.
        // Nor one that waits in the queue: late news of its progress, from before iOS
        // cancelled it, can make it look under way.
        let busy = underWay[offering.id, default: []].union(retrying[offering.id] ?? [])
            .intersection(missingParts(of: offering, in: inbox).map(\.name))
            .subtracting(inbox.queue(of: offering.id).map(\.name))
        do {
            for part in try inbox.takeNext(of: offering.id, running: busy.count) {
                guard start(part, of: offering) else { return }
            }
        } catch {
            stop(offering, because: error)
        }
    }

    private func start(_ part: ModelWeightsOffering.Part, of offering: ModelWeightsOffering) -> Bool {
        do {
            do {
                try transport.start(part, of: offering.id)
                underWay[offering.id, default: []].insert(part.name)
            } catch is ModelWeightsNotNow {
                try inbox?.putBack(part, of: offering.id)
                startLater(offering)
            }
            return true
        } catch {
            stop(offering, because: error)
            return false
        }
    }

    /// Asks again every few seconds while Cairn is in front. In the background iOS
    /// would refuse again, and could suspend Cairn while it holds the inbox's lock,
    /// which ends it. `resume()` goes on then.
    private func startLater(_ offering: ModelWeightsOffering) {
        guard isInFront, waiting.insert(offering.id).inserted else { return }
        Task {
            try? await Task.sleep(for: retryDelay)
            waiting.remove(offering.id)
            if isInFront, wanted(offering.id) != nil { startNext(of: offering) }
        }
    }

    /// Stops the download, or gives up on one that stopped. Its files go too.
    public func cancel(_ offering: ModelWeightsOffering) async {
        guard state(of: offering) != .installed else { return }
        problems[offering.id] = nil
        // The folder goes first, so that nothing arriving meanwhile is kept.
        inbox?.remove(offering.id)
        retrying[offering.id] = nil
        underWay[offering.id] = nil
        // It must not touch the parts of a download started after this.
        installing[offering.id]?.cancel()
        await installing[offering.id]?.value
        await transport.cancel(offering.id)
        states[offering.id] = .absent
        received[offering.id] = nil
    }

    /// Catches up with what happened while Cairn wasn't running or in front.
    /// Call it on launch and on every return.
    public func resume() async {
        refreshInstalled()
        guard let inbox, !isResuming else { return }
        isResuming = true
        defer { isResuming = false }
        for id in inbox.models {
            guard let offering = offerings.first(where: { $0.id == id }), state(of: offering) != .installed else {
                inbox.remove(id)
                continue
            }
            guard state(of: offering) != .checking, problems[id] == nil else { continue }
            publishProgress(of: offering)
            var running = await runningParts(of: offering)
            let known = running.union(retrying[id] ?? []).union(inbox.queue(of: id).map(\.name))
            if missingParts(of: offering, in: inbox).contains(where: { !known.contains($0.name) }) {
                // A part that has just finished may be on its way into the inbox.
                try? await Task.sleep(for: grace)
                running = await runningParts(of: offering)
            }
            // Cancelled, stopped, or taken further by an event, while this waited.
            guard wanted(id) != nil else { continue }
            underWay[id] = running
            let missing = missingParts(of: offering, in: inbox)
            if missing.isEmpty {
                install(offering, from: inbox)
            } else if spaceProblem(for: missing) != nil {
                stop(offering, because: nil)
            } else {
                do {
                    let busy = running.union(retrying[id] ?? [])
                    let idle = missing.filter { !busy.contains($0.name) }
                    // Parts that were started and aren't here come last. iOS may have
                    // finished them and hands them over with the next part that
                    // arrives, as when it couldn't start the extension.
                    let queued = Set(inbox.queue(of: id).map(\.name))
                    try inbox.setQueue(
                        idle.filter { queued.contains($0.name) } + idle.filter { !queued.contains($0.name) }, of: id)
                    startNext(of: offering)
                } catch {
                    stop(offering, because: error)
                }
            }
        }
    }

    private func handle(_ event: ModelWeightsEvent) {
        switch event {
        case .received(let bytes, let model, let file):
            guard let offering = wanted(model) else { return }
            underWay[model, default: []].insert(file)
            received[model, default: [:]][file] = bytes
            publishProgress(of: offering)
        case .finished(let model, let file):
            guard let offering = wanted(model), let inbox else { return }
            underWay[model]?.remove(file)
            goOn(with: offering, in: inbox)
        case .failed(let error, let model, let file):
            guard let offering = wanted(model), let inbox else { return }
            underWay[model]?.remove(file)
            if missingParts(of: offering, in: inbox).contains(where: { $0.name == file }) {
                retry(file, of: offering, after: error)
            } else {
                // It was fetched twice, and the other one is here.
                goOn(with: offering, in: inbox)
            }
        }
    }

    private func goOn(with offering: ModelWeightsOffering, in inbox: WeightsInbox) {
        if missingParts(of: offering, in: inbox).isEmpty {
            install(offering, from: inbox)
        } else {
            publishProgress(of: offering)
            startNext(of: offering)
        }
    }

    /// Tries a part again whose connection broke, while the others go on.
    private func retry(_ name: String, of offering: ModelWeightsOffering, after error: any Error) {
        let id = offering.id
        if (error as? URLError)?.code == .cancelled {
            // By iOS: the transport doesn't report what Cairn cancels. iOS does this
            // when Cairn leaves the screen and may do nothing in the background.
            waitToStart(name, of: offering)
            return
        }
        let count = (failures[id]?[name] ?? 0) + 1
        failures[id, default: [:]][name] = count
        guard count <= Self.maximumRetries, Self.isBrokenConnection(error) else {
            stop(offering, because: error)
            return
        }
        received[id]?[name] = nil
        publishProgress(of: offering)
        retrying[id, default: []].insert(name)
        Task {
            try? await Task.sleep(for: retryDelay * count)
            // Not when it was cancelled or stopped meanwhile.
            guard retrying[id]?.remove(name) != nil, wanted(id) != nil, let inbox,
                  let part = missingParts(of: offering, in: inbox).first(where: { $0.name == name })
            else { return }
            _ = start(part, of: offering)
        }
    }

    private func waitToStart(_ name: String, of offering: ModelWeightsOffering) {
        guard let inbox, let part = missingParts(of: offering, in: inbox).first(where: { $0.name == name }) else { return }
        received[offering.id]?[name] = nil
        publishProgress(of: offering)
        do {
            try inbox.putBack(part, of: offering.id)
            startLater(offering)
        } catch {
            stop(offering, because: error)
        }
    }

    static func isBrokenConnection(_ error: any Error) -> Bool {
        let codes: [URLError.Code] = [
            .networkConnectionLost, .timedOut, .cannotConnectToHost, .cannotFindHost, .dnsLookupFailed,
        ]
        return (error as? URLError).map { codes.contains($0.code) } ?? false
    }

    /// The model, if its download is still wanted and hasn't got further.
    private func wanted(_ id: String) -> ModelWeightsOffering? {
        guard let offering = offerings.first(where: { $0.id == id }), inbox?.models.contains(id) == true,
              state(of: offering) != .checking, state(of: offering) != .installed, problems[id] == nil
        else { return nil }
        return offering
    }

    private func missingParts(of offering: ModelWeightsOffering, in inbox: WeightsInbox) -> [ModelWeightsOffering.Part] {
        let folder = inbox.folder(for: offering.id)
        return offering.files.flatMap { file in
            file.parts(of: partBytes).filter { !ModelWeightsStore.isHere($0, of: file, in: folder) }
        }
    }

    private func runningParts(of offering: ModelWeightsOffering) async -> Set<String> {
        (try? await transport.pendingFiles(of: offering.id)) ?? []
    }

    private func publishProgress(of offering: ModelWeightsOffering) {
        guard let inbox else { return }
        let missing = missingParts(of: offering, in: inbox)
        let partial = missing.reduce(0) { $0 + min(received[offering.id]?[$1.name] ?? 0, $1.bytes) }
        let here = offering.downloadBytes - missing.reduce(0) { $0 + $1.bytes }
        states[offering.id] = .downloading(received: here + partial)
    }

    /// Ends a download that can't go on. Finished parts stay for the next try.
    private func stop(_ offering: ModelWeightsOffering, because error: (any Error)?) {
        // First, so that the extension doesn't go on with it.
        inbox?.removeQueue(of: offering.id)
        problems[offering.id] = stopMessage(for: offering, error)
        states[offering.id] = .absent
        received[offering.id] = nil
        retrying[offering.id] = nil
        underWay[offering.id] = nil
        stopping.insert(offering.id)
        Task {
            await transport.cancel(offering.id)
            stopping.remove(offering.id)
        }
    }

    private func stopMessage(for offering: ModelWeightsOffering, _ error: (any Error)?) -> String {
        if let inbox, let reason = spaceProblem(for: missingParts(of: offering, in: inbox)) { return reason }
        if let error, Self.isOutOfSpace(error) {
            return "This iPhone ran out of space. Free some, then download again."
        }
        let reason = error.map { " \($0.localizedDescription)" } ?? ""
        return "The download stopped.\(reason) What had arrived was kept, so Download goes on from there."
    }

    private func spaceProblem(for parts: [ModelWeightsOffering.Part]) -> String? {
        let needed = parts.reduce(0) { $0 + $1.bytes } + Self.reservedBytes
        guard !parts.isEmpty, let free = freeBytes(), free < needed else { return nil }
        return "Not enough space. This needs \(Self.format(needed)) free, and \(Self.format(free)) is."
    }

    static func isOutOfSpace(_ error: any Error) -> Bool {
        var next: NSError? = error as NSError
        while let error = next {
            if error.domain == NSPOSIXErrorDomain, error.code == Int(ENOSPC) { return true }
            if error.domain == NSCocoaErrorDomain, error.code == NSFileWriteOutOfSpaceError { return true }
            next = error.userInfo[NSUnderlyingErrorKey] as? NSError
        }
        return false
    }

    // MARK: - Installing

    private func install(_ offering: ModelWeightsOffering, from inbox: WeightsInbox) {
        states[offering.id] = .checking
        installing[offering.id] = Task {
            defer { installing[offering.id] = nil }
            let folder = inbox.folder(for: offering.id)
            do {
                // A part that is being fetched a second time.
                await transport.cancel(offering.id)
                try await ModelWeightsStore.join(offering.files, partBytes: partBytes, in: folder)
                let isGenuine = try await ModelWeightsStore.matches(offering.files, in: folder)
                // Cancelled meanwhile.
                guard !Task.isCancelled, state(of: offering) == .checking, inbox.models.contains(offering.id) else { return }
                guard isGenuine else {
                    inbox.remove(offering.id)
                    states[offering.id] = .absent
                    problems[offering.id] = "The files that arrived aren't the expected ones, so they were deleted. Try again."
                    return
                }
                try ModelWeightsStore.keepOnly(offering.files, in: folder)
                try ModelWeightsStore.install(folder, as: offering.id, in: loader.root)
                // Also allows another try after files that couldn't be loaded.
                loader.refresh()
                refreshInstalled()
            } catch {
                guard !Task.isCancelled, state(of: offering) == .checking else { return }
                stop(offering, because: error)
            }
        }
    }

    /// Makes an installed model the one the MLX backend uses.
    public func use(_ offering: ModelWeightsOffering) {
        guard state(of: offering) == .installed, blockReason(for: offering) == nil else { return }
        loader.select(offering.id)
        refreshInstalled()
    }

    /// Deletes a model's files. True when it was the one in use, which leaves
    /// the MLX backend without the model it had.
    @discardableResult
    public func delete(_ offering: ModelWeightsOffering) -> Bool {
        guard state(of: offering) == .installed else { return false }
        problems[offering.id] = nil
        let wasInUse = inUse == offering.id
        let folder = loader.root.appending(path: offering.id, directoryHint: .isDirectory)
        let size = ModelWeightsStore.byteSize(of: folder)
        do {
            try FileManager.default.removeItem(at: folder)
            lastFreedBytes = size
        } catch {
            problems[offering.id] = "Couldn't delete the files. \(error.localizedDescription)"
            refreshInstalled()
            return false
        }
        if wasInUse {
            loader.select(nil)
            // It may still be in memory, with its files gone.
            loader.unload()
        }
        refreshInstalled()
        return wasInUse
    }

    private func refreshInstalled() {
        for offering in offerings {
            if ModelWeightsStore.holdsModel(loader.root.appending(path: offering.id)) {
                states[offering.id] = .installed
            } else if states[offering.id] == .installed {
                states[offering.id] = .absent
            }
        }
        inUse = loader.directory?.lastPathComponent
    }

    public static func format(_ bytes: UInt64) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }
}
