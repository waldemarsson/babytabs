import SwiftUI

/// What a sign-in or onboarding screen shows when an action fails. Mapped per action because the
/// same status means different things on different endpoints (a 401 from verify is a wrong code,
/// anywhere else a lost session). The backend's own error titles are English, so none is shown raw.
enum FlowError: Error, Equatable {
    case invalidEmail, sendFailed, tooManyRequests
    case invalidCode, tooManyAttempts
    case joinNotFound
    case birthDateFuture, dueDateRange
    case unreachable
    /// The I4 log actions (the spec's E1–E7).
    case sleepAlreadyRunning, sleepAlreadyStopped, sleepGone
    case startInFuture, startBeforeBirth, amountTooSmall
    /// Today's vitamin D dose was logged elsewhere: Today refreshes to the taken state, nothing shown.
    case doseAlreadyLogged
    /// I5: a start that finds a session already running opens it, nothing shown.
    case breastfeedAlreadyRunning
    /// Switch, pause or resume after the session changed on another device.
    case breastfeedChanged
    /// Finished or deleted elsewhere: back to Today, nothing shown.
    case breastfeedGone
    /// I6: the edited or deleted event is gone (deleted elsewhere): Today refreshes, nothing shown.
    case eventGone
    /// I7: the server's 200–30000 g and birth-date…today rules for a logged weight.
    case weightOutOfRange, weightDateOutOfRange
    /// I6: a field the server rejected with a message the app has no copy for (a segment outside
    /// the baby's days, a sleep ending before it starts), shown as the server wrote it.
    case rejected(String)
    /// Anything else: "Something went wrong (status)".
    case failed(status: Int?)
    /// The session is gone; the router has already moved to sign-in, so nothing is shown.
    case signedOut
    /// A 409: the account changed elsewhere (already in a household); the router re-routes.
    case conflict

    static func requestCode(_ error: any Error) -> FlowError {
        switch error as? APIError {
        case .rateLimited: .tooManyRequests
        case .server(status: 502): .sendFailed
        case .validation: .invalidEmail
        default: general(error)
        }
    }

    static func verify(_ error: any Error) -> FlowError {
        switch error as? APIError {
        // Wrong, expired, replayed or out of attempts: one message, like the API and the PWA.
        case .signedOut: .invalidCode
        case .rateLimited: .tooManyAttempts
        default: general(error)
        }
    }

    static func join(_ error: any Error) -> FlowError {
        if case .http(status: 404, _) = error as? APIError { return .joinNotFound }
        return general(error)
    }

    static func addBaby(_ error: any Error) -> FlowError {
        if case .validation(let fields, _) = error as? APIError {
            if fields["dueDate"] != nil { return .dueDateRange }
            if fields["birthDate"] != nil { return .birthDateFuture }
        }
        return general(error)
    }

    static func general(_ error: any Error) -> FlowError {
        switch error as? APIError {
        case .signedOut: .signedOut
        case .unreachable: .unreachable
        case .http(status: 409, _): .conflict
        case .http(let status, _), .server(let status): .failed(status: status)
        case .rateLimited: .failed(status: 429)
        case .validation, .decoding, nil: .failed(status: nil)
        }
    }

    /// `nil` when the router has already handled it and the screen should stay quiet.
    var message: LocalizedStringKey? {
        switch self {
        case .invalidEmail: "Enter a valid email address."
        case .sendFailed: "We couldn't send the code right now. Try again in a moment."
        case .tooManyRequests: "Too many code requests. Wait a few minutes, then try again."
        case .invalidCode: "That code is invalid or has expired. Request a new one if it has been a while."
        case .tooManyAttempts: "Too many attempts. Wait a minute, then try again."
        case .joinNotFound: "No household has that code. Check it and try again."
        case .birthDateFuture: "Birth date can't be in the future."
        case .dueDateRange: "Due date must be within 60 days of the birth date."
        case .unreachable: "Can't reach BabyTabs"
        case .sleepAlreadyRunning: "A sleep is already running."
        case .sleepAlreadyStopped: "This sleep has already been stopped."
        case .sleepGone: "This sleep no longer exists."
        case .startInFuture: "The start time can't be in the future."
        case .startBeforeBirth: "Start time can't be before the birth date."
        case .amountTooSmall: "Enter an amount above 0 ml."
        case .breastfeedChanged: "This feed changed on another device."
        case .failed(status: let status?): "Something went wrong (\(status))"
        case .failed(status: nil): "Something went wrong"
        case .rejected(let message): LocalizedStringKey(message)
        case .weightOutOfRange: "Enter a weight between 200 and 30 000 g."
        case .weightDateOutOfRange: "The date must be between the birth date and today."
        case .signedOut, .conflict, .doseAlreadyLogged, .breastfeedAlreadyRunning, .breastfeedGone, .eventGone: nil
        }
    }
}
