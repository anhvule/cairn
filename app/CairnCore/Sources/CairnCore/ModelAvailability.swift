import FoundationModels

/// Whether Cairn's AI features can run right now, and if not, why.
public enum ModelAvailability: Equatable, Sendable, CaseIterable {
    case available
    /// The hardware doesn't support Apple Intelligence.
    case deviceNotEligible
    /// Apple Intelligence is turned off in Settings.
    case appleIntelligenceOff
    /// The model is still downloading.
    case modelNotReady
    /// A reason this version of Cairn doesn't know about.
    case unavailable

    /// The system model's current availability.
    public static var system: ModelAvailability {
        ModelAvailability(SystemLanguageModel.default.availability)
    }

    init(_ availability: SystemLanguageModel.Availability) {
        switch availability {
        case .available:
            self = .available
        case .unavailable(.deviceNotEligible):
            self = .deviceNotEligible
        case .unavailable(.appleIntelligenceNotEnabled):
            self = .appleIntelligenceOff
        case .unavailable(.modelNotReady):
            self = .modelNotReady
        case .unavailable:
            self = .unavailable
        }
    }

    /// The plain-language explanation to show, or `nil` when AI features work.
    public var notice: AvailabilityNotice? {
        switch self {
        case .available:
            nil
        case .deviceNotEligible:
            AvailabilityNotice(
                title: "AI features aren't available on this iPhone",
                message: "This iPhone doesn't support Apple Intelligence. You can still capture and browse notes."
            )
        case .appleIntelligenceOff:
            AvailabilityNotice(
                title: "Apple Intelligence is off",
                message: "To turn it on, open Settings, tap Apple Intelligence & Siri, then turn on Apple Intelligence. You can still capture and browse notes."
            )
        case .modelNotReady:
            AvailabilityNotice(
                title: "Downloading the model",
                message: "The on-device model is still downloading. AI features turn on by themselves when it's ready. You can still capture and browse notes.",
                isInProgress: true
            )
        case .unavailable:
            AvailabilityNotice(
                title: "AI features aren't available right now",
                message: "The on-device model can't be used at the moment. You can still capture and browse notes."
            )
        }
    }
}

/// Why AI features are off, in words for the person using the app.
public struct AvailabilityNotice: Equatable, Sendable {
    public let title: String
    public let message: String
    /// True while the reason is expected to clear on its own.
    public let isInProgress: Bool

    init(title: String, message: String, isInProgress: Bool = false) {
        self.title = title
        self.message = message
        self.isInProgress = isInProgress
    }
}
