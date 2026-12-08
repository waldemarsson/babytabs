import SwiftUI

/// What a screen shows when a local store action fails.
enum FlowError: Error, Equatable {
    case birthDateFuture, dueDateRange
    case sleepAlreadyRunning, sleepAlreadyStopped, sleepGone
    case startInFuture, startBeforeBirth, amountTooSmall
    /// Today's vitamin D dose was already logged: Today refreshes to the taken state, nothing shown.
    case doseAlreadyLogged
    /// A breastfeed start that finds a session already running opens it, nothing shown.
    case breastfeedAlreadyRunning
    /// Switch, pause or resume after the session state changed.
    case breastfeedChanged
    /// Finished or deleted: back to Today, nothing shown.
    case breastfeedGone
    /// The edited or deleted event is gone: Today refreshes, nothing shown.
    case eventGone
    /// The 200–30000 g and birth-date…today rules for a weight.
    case weightOutOfRange, weightDateOutOfRange
    /// A validation rule without dedicated copy (e.g. a sleep ending before it starts).
    case rejected(String)
    /// Anything else: "Something went wrong".
    case failed

    static func addBaby(_ error: any Error) -> FlowError {
        if case .validation(let field, _) = error as? LocalStoreError {
            if field == "dueDate" { return .dueDateRange }
            if field == "birthDate" { return .birthDateFuture }
        }
        return general(error)
    }

    static func startSleep(_ error: any Error) -> FlowError {
        if case .conflict(.activeSleepExists) = error as? LocalStoreError { return .sleepAlreadyRunning }
        return general(error)
    }

    static func stopSleep(_ error: any Error) -> FlowError {
        switch error as? LocalStoreError {
        case .conflict(.sleepAlreadyStopped): .sleepAlreadyStopped
        case .notFound: .sleepGone
        default: general(error)
        }
    }

    static func editSleepStart(_ error: any Error) -> FlowError {
        switch error as? LocalStoreError {
        case .validation(let field, let message) where field == "startTime":
            message.localizedCaseInsensitiveContains("future") ? .startInFuture : .startBeforeBirth
        case .notFound: .sleepGone
        default: general(error)
        }
    }

    static func logBottle(_ error: any Error) -> FlowError {
        if case .validation(let field, _) = error as? LocalStoreError, field == "amountMl" { return .amountTooSmall }
        return general(error)
    }

    static func logVitaminD(_ error: any Error) -> FlowError {
        if case .conflict(.vitaminDAlreadyLogged) = error as? LocalStoreError { return .doseAlreadyLogged }
        return general(error)
    }

    static func startBreastfeed(_ error: any Error) -> FlowError {
        if case .conflict(.activeBreastfeedExists) = error as? LocalStoreError { return .breastfeedAlreadyRunning }
        return general(error)
    }

    static func breastfeedAction(_ error: any Error) -> FlowError {
        switch error as? LocalStoreError {
        case .conflict: .breastfeedChanged
        case .notFound: .breastfeedGone
        default: general(error)
        }
    }

    static func finishBreastfeed(_ error: any Error) -> FlowError {
        switch error as? LocalStoreError {
        case .conflict(.breastfeedAlreadyFinished), .notFound: .breastfeedGone
        default: general(error)
        }
    }

    static func editEvent(_ error: any Error) -> FlowError {
        switch error as? LocalStoreError {
        case .validation(let field, _) where field == "startTime": editSleepStart(error)
        case .validation(_, let message): .rejected(message)
        case .notFound: .eventGone
        default: general(error)
        }
    }

    static func deleteEvent(_ error: any Error) -> FlowError {
        if case .notFound = error as? LocalStoreError { return .eventGone }
        return general(error)
    }

    static func logWeight(_ error: any Error) -> FlowError {
        if case .validation(let field, _) = error as? LocalStoreError {
            if field == "grams" { return .weightOutOfRange }
            if field == "measuredOn" { return .weightDateOutOfRange }
        }
        return general(error)
    }

    static func editWeight(_ error: any Error) -> FlowError {
        switch error as? LocalStoreError {
        case .validation(let field, _) where field == "grams": .weightOutOfRange
        case .validation(let field, _) where field == "measuredOn": .weightDateOutOfRange
        case .notFound: .eventGone
        default: general(error)
        }
    }

    static func general(_ error: any Error) -> FlowError {
        switch error as? LocalStoreError {
        case .validation(_, let message): .rejected(message)
        default: .failed
        }
    }

    /// `nil` when the caller handles the state transition silently.
    var message: LocalizedStringKey? {
        switch self {
        case .birthDateFuture: "Birth date can't be in the future."
        case .dueDateRange: "Due date must be within 60 days of the birth date."
        case .sleepAlreadyRunning: "A sleep is already running."
        case .sleepAlreadyStopped: "This sleep has already been stopped."
        case .sleepGone: "This sleep no longer exists."
        case .startInFuture: "The start time can't be in the future."
        case .startBeforeBirth: "Start time can't be before the birth date."
        case .amountTooSmall: "Enter an amount above 0 ml."
        case .breastfeedChanged: "This feed changed on another device."
        case .failed: "Something went wrong"
        case .rejected(let message): LocalizedStringKey(message)
        case .weightOutOfRange: "Enter a weight between 200 and 30 000 g."
        case .weightDateOutOfRange: "The date must be between the birth date and today."
        case .doseAlreadyLogged, .breastfeedAlreadyRunning, .breastfeedGone, .eventGone: nil
        }
    }
}
