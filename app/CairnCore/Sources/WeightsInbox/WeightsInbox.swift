import Foundation

/// Where finished downloads wait until Cairn has checked them. The app and its
/// download extension share it, because iOS hands a finished file to whichever
/// of them is running ([#19](https://github.com/anhvule/cairn/issues/19)).
///
/// It has a folder for each model being downloaded. The folder is made when the
/// download starts and removed when it is cancelled, so a file that arrives
/// without one is not wanted any more.
public struct WeightsInbox: Sendable {
    public static let appGroup = "group.dev.anhvule.cairn"

    public let root: URL

    public init(root: URL) { self.root = root }

    /// `nil` when the app was signed without the app group.
    public init?(appGroup: String = Self.appGroup) {
        guard let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)
        else { return nil }
        // Caches: not backed up, and iOS may empty it when the disk is full.
        root = container.appending(path: "Library/Caches/ModelDownloads", directoryHint: .isDirectory)
    }

    /// The name of one file's download, which both sides can take apart.
    public static func identifier(model: String, file: String) -> String { "\(model)/\(file)" }

    /// `nil` for a name that isn't one of ours or would leave the inbox.
    public static func parts(of identifier: String) -> (model: String, file: String)? {
        let parts = identifier.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 2, parts.allSatisfy({ !$0.isEmpty && !$0.hasPrefix(".") }) else { return nil }
        return (parts[0], parts[1])
    }

    public func folder(for model: String) -> URL {
        root.appending(path: model, directoryHint: .isDirectory)
    }

    /// The models being downloaded.
    public var models: [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? [])
            .filter { !$0.hasPrefix(".") }.sorted()
    }

    public func open(_ model: String) throws {
        try FileManager.default.createDirectory(at: folder(for: model), withIntermediateDirectories: true)
    }

    public func remove(_ model: String) {
        try? FileManager.default.removeItem(at: folder(for: model))
    }

    /// Writes down which parts nobody has started yet, for whoever starts the next.
    public func setQueue(_ parts: [WeightsPart], of model: String) throws {
        try JSONEncoder().encode(parts).write(to: queueFile(of: model), options: .atomic)
    }

    public func queue(of model: String) -> [WeightsPart] {
        guard let data = try? Data(contentsOf: queueFile(of: model)) else { return [] }
        return (try? JSONDecoder().decode([WeightsPart].self, from: data)) ?? []
    }

    public func removeQueue(of model: String) {
        try? FileManager.default.removeItem(at: queueFile(of: model))
    }

    private func queueFile(of model: String) -> URL { folder(for: model).appending(path: "queue.json") }

    /// What to start now, when `running` parts are under way. They leave the queue:
    /// a part that iOS has finished but not handed over looks missing, and would
    /// otherwise be fetched twice.
    public func takeNext(of model: String, running: Int) throws -> [WeightsPart] {
        let queue = queue(of: model)
        let next = queue.prefix(max(0, WeightsPart.atOnce - running))
        if !next.isEmpty { try setQueue(Array(queue.dropFirst(next.count)), of: model) }
        return Array(next)
    }

    /// Takes a finished file. iOS deletes it as soon as its callback returns, so
    /// this moves it before returning. False when nobody waits for the file.
    @discardableResult
    public func receive(_ file: URL, identifier: String) throws -> Bool {
        guard let (model, name) = Self.parts(of: identifier),
              FileManager.default.fileExists(atPath: folder(for: model).path)
        else { return false }
        let place = folder(for: model).appending(path: name, directoryHint: .notDirectory)
        if FileManager.default.fileExists(atPath: place.path) {
            try FileManager.default.removeItem(at: place)
        }
        try FileManager.default.moveItem(at: file, to: place)
        return true
    }
}
