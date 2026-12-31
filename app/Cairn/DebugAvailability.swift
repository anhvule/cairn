#if DEBUG
import CairnCore
import Foundation

/// Pretends the model is unavailable, to see each explanation on any simulator:
///
///     -cairn-availability deviceNotEligible | appleIntelligenceOff | modelNotReady | unavailable
///     -cairn-availability-ready-after <seconds>   # then report the real availability
///     -cairn-context-size <tokens>   # shrink the window, to see long notes split or fail
enum DebugAvailability {
    static var isPretending: Bool {
        let defaults = UserDefaults.standard
        return defaults.string(forKey: "cairn-availability") != nil || defaults.integer(forKey: "cairn-context-size") > 0
    }

    @MainActor
    static func contextBudget(for backend: LanguageModelBackend) -> ContextBudget {
        var budget = LanguageModelBackend.contextBudget(for: backend)
        let size = UserDefaults.standard.integer(forKey: "cairn-context-size")
        if size > 0 {
            budget.contextSize = size
        }
        return budget
    }

    static func languageModelBackend() -> LanguageModelBackend? {
        guard let raw = UserDefaults.standard.string(forKey: "cairn-language-model-backend") else { return nil }
        return LanguageModelBackend(rawValue: raw)
    }

    @MainActor
    static func provider(for backend: LanguageModelBackend) -> (@MainActor () -> ModelAvailability)? {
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
        return { Date.now < readyAt ? forced : .current(for: backend) }
    }
}
#endif
