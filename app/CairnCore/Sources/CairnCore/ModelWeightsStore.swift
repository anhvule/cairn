import CryptoKit
import Foundation

/// The folders of model files in `Documents/models`, one for each model
/// ([#16](https://github.com/anhvule/cairn/issues/16), [#19](https://github.com/anhvule/cairn/issues/19)).
public enum ModelWeightsStore: Sendable {
    public static let root = URL.documentsDirectory.appending(path: "models", directoryHint: .isDirectory)

    /// True for a folder with a model's configuration and at least one weight file.
    static func holdsModel(_ folder: URL) -> Bool {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return files.contains("config.json") && files.contains { $0.hasSuffix(".safetensors") }
    }

    public static func folder(for id: String) -> URL {
        root.appending(path: id, directoryHint: .isDirectory)
    }

    static func byteSize(of url: URL) -> UInt64 {
        guard let enumerator = FileManager.default.enumerator(
            at: url, includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey])
        else { return 0 }
        var total: UInt64 = 0
        for case let file as URL in enumerator {
            guard let values = try? file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                values.isRegularFile == true, let size = values.fileSize
            else { continue }
            total += UInt64(size)
        }
        return total
    }

    static func size(of file: URL) -> UInt64? {
        // Not `resourceValues`: a URL keeps the answer it gave before.
        (try? FileManager.default.attributesOfItem(atPath: file.path))?[.size] as? UInt64
    }

    /// Whether the folder has every one of these files, unchanged. Reads them all,
    /// which takes about a second for a gigabyte.
    @concurrent
    static func matches(_ files: [ModelWeightsOffering.File], in folder: URL) async throws -> Bool {
        for file in files {
            let url = folder.appending(path: file.name)
            guard size(of: url) == file.bytes else { return false }
            let handle = try FileHandle(forReadingFrom: url)
            defer { try? handle.close() }
            var hash = SHA256()
            while let part = try handle.read(upToCount: 4 * 1_048_576), !part.isEmpty {
                try Task.checkCancellation()
                hash.update(data: part)
            }
            guard hash.finalize().map({ String(format: "%02x", $0) }).joined() == file.sha256 else { return false }
        }
        return true
    }

    /// Moves a checked folder to where the MLX backend looks. A model is there
    /// whole or not at all, because this is a rename.
    static func install(_ folder: URL, as id: String, in root: URL) throws {
        let files = FileManager.default
        try files.createDirectory(at: root, withIntermediateDirectories: true)
        var place = root.appending(path: id, directoryHint: .isDirectory)
        if files.fileExists(atPath: place.path) { try files.removeItem(at: place) }
        try files.moveItem(at: folder, to: place)
        // A gigabyte that can be downloaded again doesn't belong in a backup.
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? place.setResourceValues(values)
    }
}
