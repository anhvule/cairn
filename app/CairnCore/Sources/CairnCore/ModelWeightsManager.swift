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
    private var states: [ModelWeightsOffering.ID: State] = [:]
    private var problems: [ModelWeightsOffering.ID: String] = [:]
    /// Downloads that stopped and that iOS hasn't finished cancelling.
    private var stopping: Set<ModelWeightsOffering.ID> = []

    /// Bytes of each unfinished file so far.
    @ObservationIgnored private var received: [ModelWeightsOffering.ID: [String: UInt64]] = [:]
    @ObservationIgnored private let transport: any ModelWeightsTransport
    /// `nil` when the app was signed without its app group.
    @ObservationIgnored private let inbox: WeightsInbox?
    @ObservationIgnored private let loader: MLXLanguageModelLoader
    @ObservationIgnored private let freeBytes: () -> UInt64?
    @ObservationIgnored private let grace: Duration
    @ObservationIgnored private var isResuming = false

    /// Left free for the rest of the phone, notes included.
    static let reservedBytes: UInt64 = 500_000_000

    public init(
        offerings: [ModelWeightsOffering] = ModelWeightsOffering.catalog,
        transport: any ModelWeightsTransport,
        inbox: WeightsInbox?,
        loader: MLXLanguageModelLoader = .shared,
        freeBytes: @escaping () -> UInt64? = ModelWeightsManager.freeBytes,
        grace: Duration = .seconds(1)
    ) {
        self.offerings = offerings
        self.transport = transport
        self.inbox = inbox
        self.loader = loader
        self.freeBytes = freeBytes
        self.grace = grace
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

    /// Starts the download, or goes on with one that stopped: files that are
    /// already here are kept.
    public func download(_ offering: ModelWeightsOffering) {
        guard canDownload(offering) else { return }
        problems[offering.id] = nil
        lastFreedBytes = nil
        guard let inbox else {
            problems[offering.id] = "This copy of Cairn can't download models: it was signed without its app group."
            return
        }
        let missing = missingFiles(of: offering, in: inbox)
        if let reason = spaceProblem(for: missing) {
            problems[offering.id] = reason
            return
        }
        do {
            try inbox.open(offering.id)
            received[offering.id] = [:]
            publishProgress(of: offering)
            for file in missing { try transport.start(file, of: offering.id) }
            if missing.isEmpty { install(offering, from: inbox) }
        } catch {
            stop(offering, because: error)
        }
    }

    /// Stops the download, or gives up on one that stopped. Its files go too.
    public func cancel(_ offering: ModelWeightsOffering) async {
        guard state(of: offering) != .installed else { return }
        problems[offering.id] = nil
        // The folder goes first, so that nothing arriving meanwhile is kept.
        inbox?.remove(offering.id)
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
            var lost = await lostFiles(of: offering, in: inbox)
            if !lost.isEmpty {
                // A file that has just finished may be on its way into the inbox.
                try? await Task.sleep(for: grace)
                lost = await lostFiles(of: offering, in: inbox)
            }
            // Cancelled, or taken further by an event, while this waited.
            guard inbox.models.contains(id), state(of: offering) != .checking, state(of: offering) != .installed
            else { continue }
            if !lost.isEmpty {
                stop(offering, because: nil)
            } else if missingFiles(of: offering, in: inbox).isEmpty {
                install(offering, from: inbox)
            }
        }
    }

    private func handle(_ event: ModelWeightsEvent) {
        switch event {
        case .received(let bytes, let model, let file):
            guard let offering = wanted(model) else { return }
            received[model, default: [:]][file] = bytes
            publishProgress(of: offering)
        case .finished(let model, _):
            guard let offering = wanted(model), let inbox else { return }
            if missingFiles(of: offering, in: inbox).isEmpty {
                install(offering, from: inbox)
            } else {
                publishProgress(of: offering)
            }
        case .failed(let error, let model):
            guard let offering = wanted(model) else { return }
            stop(offering, because: error)
        }
    }

    /// The model, if its download is still wanted and hasn't got further.
    private func wanted(_ id: String) -> ModelWeightsOffering? {
        guard let offering = offerings.first(where: { $0.id == id }), inbox?.models.contains(id) == true,
              state(of: offering) != .checking, state(of: offering) != .installed, problems[id] == nil
        else { return nil }
        return offering
    }

    private func missingFiles(of offering: ModelWeightsOffering, in inbox: WeightsInbox) -> [ModelWeightsOffering.File] {
        offering.files.filter {
            ModelWeightsStore.size(of: inbox.folder(for: offering.id).appending(path: $0.name)) != $0.bytes
        }
    }

    /// Files that are neither here nor on their way.
    private func lostFiles(of offering: ModelWeightsOffering, in inbox: WeightsInbox) async -> Set<String> {
        // Asked first: a file that finishes in between is then in both.
        let pending = (try? await transport.pendingFiles(of: offering.id)) ?? []
        return Set(missingFiles(of: offering, in: inbox).map(\.name)).subtracting(pending)
    }

    private func publishProgress(of offering: ModelWeightsOffering) {
        guard let inbox else { return }
        let missing = missingFiles(of: offering, in: inbox)
        let partial = missing.reduce(0) { $0 + min(received[offering.id]?[$1.name] ?? 0, $1.bytes) }
        let here = offering.downloadBytes - missing.reduce(0) { $0 + $1.bytes }
        states[offering.id] = .downloading(received: here + partial)
    }

    /// Ends a download that can't go on. Finished files stay for the next try.
    private func stop(_ offering: ModelWeightsOffering, because error: (any Error)?) {
        problems[offering.id] = stopMessage(for: offering, error)
        states[offering.id] = .absent
        received[offering.id] = nil
        stopping.insert(offering.id)
        Task {
            await transport.cancel(offering.id)
            stopping.remove(offering.id)
        }
    }

    private func stopMessage(for offering: ModelWeightsOffering, _ error: (any Error)?) -> String {
        if let inbox, let reason = spaceProblem(for: missingFiles(of: offering, in: inbox)) { return reason }
        if let error, Self.isOutOfSpace(error) {
            return "This iPhone ran out of space. Free some, then download again."
        }
        let reason = error.map { " \($0.localizedDescription)" } ?? ""
        return "The download stopped.\(reason) Files that are complete were kept."
    }

    private func spaceProblem(for files: [ModelWeightsOffering.File]) -> String? {
        let needed = files.reduce(0) { $0 + $1.bytes } + Self.reservedBytes
        guard !files.isEmpty, let free = freeBytes(), free < needed else { return nil }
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
        Task {
            let folder = inbox.folder(for: offering.id)
            do {
                let isGenuine = try await ModelWeightsStore.matches(offering.files, in: folder)
                // Cancelled meanwhile.
                guard state(of: offering) == .checking, inbox.models.contains(offering.id) else { return }
                guard isGenuine else {
                    inbox.remove(offering.id)
                    states[offering.id] = .absent
                    problems[offering.id] = "The files that arrived aren't the expected ones, so they were deleted. Try again."
                    return
                }
                try ModelWeightsStore.install(folder, as: offering.id, in: loader.root)
                // Also allows another try after files that couldn't be loaded.
                loader.refresh()
                refreshInstalled()
            } catch {
                guard state(of: offering) == .checking else { return }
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
