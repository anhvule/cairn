#if DEBUG
import CairnCore
import Foundation

/// Pretends the model is unavailable, to see each explanation on any simulator:
///
///     -cairn-availability deviceNotEligible | appleIntelligenceOff | modelNotReady | unavailable
///     -cairn-availability-ready-after <seconds>   # then report the real availability
enum DebugAvailability {
    @MainActor
    static func provider() -> (@MainActor () -> ModelAvailability)? {
        let defaults = UserDefaults.standard
        let forced: ModelAvailability
        switch defaults.string(forKey: "cairn-availability") {
        case "deviceNotEligible": forced = .deviceNotEligible
        case "appleIntelligenceOff": forced = .appleIntelligenceOff
        case "modelNotReady": forced = .modelNotReady
        case "unavailable": forced = .unavailable
        default: return nil
        }
        let delay = defaults.double(forKey: "cairn-availability-ready-after")
        let readyAt = delay > 0 ? Date.now.addingTimeInterval(delay) : .distantFuture
        return { Date.now < readyAt ? forced : .system }
    }
}
#endif
