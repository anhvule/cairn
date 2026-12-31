import Foundation

/// On-disk MLX folders at `Documents/models/<offering id>` ([#16](https://github.com/anhvule/cairn/issues/16), [#19](https://github.com/anhvule/cairn/issues/19)).
public enum ModelWeightsStore: Sendable {
    public static let root = URL.documentsDirectory.appending(path: "models", directoryHint: .isDirectory)

    /// Where the chosen folder's name is kept.
    static let selectionKey = "cairn.mlx-model-folder"

    /// True for a folder with a model's configuration and at least one weight file.
    static func holdsModel(_ folder: URL) -> Bool {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return files.contains("config.json") && files.contains { $0.hasSuffix(".safetensors") }
    }

    public static func folder(for offeringID: String) -> URL {
        root.appending(path: offeringID, directoryHint: .isDirectory)
    }

    public static func isInstalled(_ offeringID: String) -> Bool {
        var isDir: ObjCBool = false
        let path = folder(for: offeringID).path
        return FileManager.default.fileExists(atPath: path, isDirectory: &isDir) && isDir.boolValue
    }

    public static func installedBytes(_ offeringID: String) -> UInt64 {
        byteSize(of: folder(for: offeringID))
    }

    public static func byteSize(of url: URL) -> UInt64 {
        let manager = FileManager.default
        guard let enumerator = manager.enumerator(
            at: url,
            includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey],
            options: [.skipsHiddenFiles])
        else { return 0 }
        var total: UInt64 = 0
        for case let file as URL in enumerator {
            guard let values = try? file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                values.isRegularFile == true,
                let size = values.fileSize
            else { continue }
            total += UInt64(size)
        }
        return total
    }

    @discardableResult
    public static func deleteInstalled(_ offeringID: String) throws -> UInt64 {
        let folder = folder(for: offeringID)
        let freed = byteSize(of: folder)
        if FileManager.default.fileExists(atPath: folder.path) {
            try FileManager.default.removeItem(at: folder)
        }
        return freed
    }

    public static func ensureRoot() throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    @MainActor
    public static func selectForMLXBackend(_ offeringID: String) {
        UserDefaults.standard.set(offeringID, forKey: selectionKey)
        MLXLanguageModelLoader.shared.refresh()
    }
}