import Foundation

/// One captured item and its text.
public struct Note: Identifiable, Hashable, Sendable {
    public let id: UUID
    public let text: String
    public let createdAt: Date

    public init(id: UUID, text: String, createdAt: Date) {
        self.id = id
        self.text = text
        self.createdAt = createdAt
    }
}

/// Why a Capture was refused.
public enum CaptureError: Error, Equatable, Sendable {
    /// The text was empty once surrounding whitespace and newlines were removed.
    case emptyText
}
