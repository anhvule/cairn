import Foundation

/// Blocks MLX models that would take too much of physical RAM ([#19](https://github.com/anhvule/cairn/issues/19)).
public enum ModelMemoryPolicy: Sendable {
    /// Maximum fraction of `physicalMemory` for one loaded model (8 GB iPhone 15 Pro Max reference).
    public static let safeMemoryFraction = 0.45

    public static var devicePhysicalMemory: UInt64 {
        UInt64(ProcessInfo.processInfo.physicalMemory)
    }

    public static var maximumEstimatedModelMemory: UInt64 {
        UInt64(Double(devicePhysicalMemory) * safeMemoryFraction)
    }

    public static func fitsDevice(estimatedMemoryBytes: UInt64) -> Bool {
        estimatedMemoryBytes <= maximumEstimatedModelMemory
    }

    public static func blockReason(estimatedMemoryBytes: UInt64) -> String? {
        guard !fitsDevice(estimatedMemoryBytes: estimatedMemoryBytes) else { return nil }
        let need = ByteCountFormatter.string(fromByteCount: Int64(estimatedMemoryBytes), countStyle: .memory)
        let budget = ByteCountFormatter.string(
            fromByteCount: Int64(maximumEstimatedModelMemory),
            countStyle: .memory)
        return
            "This model needs about \(need) of memory when loaded. Cairn allows up to about \(budget) (\(Int(safeMemoryFraction * 100))% of this device’s RAM) so notes and other apps stay responsive."
    }
}