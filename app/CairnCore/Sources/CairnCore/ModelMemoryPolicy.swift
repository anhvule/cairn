import Foundation
import os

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

    /// Room a loaded model needs beyond its weights. For Qwen3 1.7B, 4,096 tokens
    /// of context come to about 470 MB (calculated), and spike 15 measured 146 MB
    /// for everything else.
    static let loadHeadroomBytes: UInt64 = 650_000_000

    /// Whether weights of this size can be loaded into what the app may still use.
    static func canLoad(weightBytes: UInt64, availableMemory: UInt64) -> Bool {
        weightBytes + loadHeadroomBytes <= availableMemory
    }

    /// What iOS still lets this app allocate before ending it, or `nil` on a
    /// simulator, which has no such limit.
    @Sendable
    static func availableMemory() -> UInt64? {
        #if targetEnvironment(simulator)
        nil
        #else
        UInt64(os_proc_available_memory())
        #endif
    }

    public static func fitsDevice(estimatedMemoryBytes: UInt64) -> Bool {
        estimatedMemoryBytes <= maximumEstimatedModelMemory
    }

    public static func blockReason(estimatedMemoryBytes: UInt64) -> String? {
        guard !fitsDevice(estimatedMemoryBytes: estimatedMemoryBytes) else { return nil }
        let need = format(estimatedMemoryBytes)
        let budget = format(maximumEstimatedModelMemory)
        return
            "This model needs about \(need) of memory when loaded. Cairn allows up to about \(budget) (\(Int(safeMemoryFraction * 100))% of this device’s RAM) so notes and other apps stay responsive."
    }

    /// Memory is counted in units of 1,024, as in the size of a phone's RAM.
    public static func format(_ bytes: UInt64) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .memory)
    }
}
