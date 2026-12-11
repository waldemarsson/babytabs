import Foundation

/// Deterministic domain errors returned by `LocalStore` (replaces HTTP 404/409/422 status codes).
public enum LocalStoreError: Error, Equatable, Sendable {
    case validation(field: String, message: String)
    case conflict(ConflictReason)
    case notFound(String)

    public enum ConflictReason: Equatable, Sendable {
        case householdAlreadyExists
        case activeSleepExists
        case sleepAlreadyStopped
        case sleepOverlaps
        case activeBreastfeedExists
        case breastfeedAlreadyFinished
        case breastfeedNotPaused
        case breastfeedAlreadyPaused
        case breastfeedNoActiveSegment
        case breastfeedInvalidState
        case vitaminDAlreadyLogged
    }
}
