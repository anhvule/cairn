import Foundation

public enum ModelWeightsError: Error, Sendable {
    case catalogMissing
    case downloadUnavailable
    case downloadFailed(String)
    case notInstalled
}