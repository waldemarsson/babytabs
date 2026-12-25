import Foundation

/// What a screen shows when a local store action fails.
public enum FlowError: Error, Equatable {
    case birthDateFuture, dueDateRange
    case sleepAlreadyRunning, sleepAlreadyStopped, sleepGone
    case startInFuture, startBeforeBirth, amountTooSmall
    /// A bottle, diaper or breastfeeding side outside the birth date…now.
    case timeInFuture, timeBeforeBirth
    /// A past sleep's own rules: ends after it starts, not in the future, at most 24 h, no overlap.
    case endBeforeStart, endInFuture, sleepTooLong, sleepOverlaps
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

    public static func addBaby(_ error: any Error) -> FlowError {
        if case .validation(let field, _) = error as? LocalStoreError {
            if field == "dueDate" { return .dueDateRange }
            if field == "birthDate" { return .birthDateFuture }
        }
        return general(error)
    }

    public static func startSleep(_ error: any Error) -> FlowError {
        if case .conflict(.activeSleepExists) = error as? LocalStoreError { return .sleepAlreadyRunning }
        if case .validation(let field, _) = error as? LocalStoreError, field == "startTime" {
            return editSleepStart(error)
        }
        return general(error)
    }

    public static func stopSleep(_ error: any Error) -> FlowError {
        switch error as? LocalStoreError {
        case .conflict(.sleepAlreadyStopped): .sleepAlreadyStopped
        case .notFound: .sleepGone
        default: general(error)
        }
    }

    public static func editSleepStart(_ error: any Error) -> FlowError {
        switch error as? LocalStoreError {
        case .validation(let field, let message) where field == "startTime":
            message.localizedCaseInsensitiveContains("future") ? .startInFuture : .startBeforeBirth
        case .notFound: .sleepGone
        default: general(error)
        }
    }

    public static func logCompletedSleep(_ error: any Error) -> FlowError {
        switch error as? LocalStoreError {
        case .validation(let field, let message) where field == "endTime":
            message.localizedCaseInsensitiveContains("future") ? .endInFuture : .endBeforeStart
        case .validation(let field, _) where field == "startTime": .startBeforeBirth
        case .validation(let field, _) where field == "duration": .sleepTooLong
        case .conflict(.sleepOverlaps): .sleepOverlaps
        default: general(error)
        }
    }

    public static func logBottle(_ error: any Error) -> FlowError {
        if case .validation(let field, _) = error as? LocalStoreError, field == "amountMl" { return .amountTooSmall }
        return general(error)
    }

    public static func logVitaminD(_ error: any Error) -> FlowError {
        if case .conflict(.vitaminDAlreadyLogged) = error as? LocalStoreError { return .doseAlreadyLogged }
        return general(error)
    }

    public static func startBreastfeed(_ error: any Error) -> FlowError {
        if case .conflict(.activeBreastfeedExists) = error as? LocalStoreError { return .breastfeedAlreadyRunning }
        return general(error)
    }

    public static func breastfeedAction(_ error: any Error) -> FlowError {
        switch error as? LocalStoreError {
        case .conflict: .breastfeedChanged
        case .notFound: .breastfeedGone
        default: general(error)
        }
    }

    public static func finishBreastfeed(_ error: any Error) -> FlowError {
        switch error as? LocalStoreError {
        case .conflict(.breastfeedAlreadyFinished), .notFound: .breastfeedGone
        default: general(error)
        }
    }

    public static func editEvent(_ error: any Error) -> FlowError {
        switch error as? LocalStoreError {
        case .validation(let field, _) where field == "startTime": editSleepStart(error)
        case .validation("endTime", let message) where message.contains("greater"): .endBeforeStart
        case .notFound: .eventGone
        default: general(error)
        }
    }

    public static func deleteEvent(_ error: any Error) -> FlowError {
        if case .notFound = error as? LocalStoreError { return .eventGone }
        return general(error)
    }

    public static func logWeight(_ error: any Error) -> FlowError {
        if case .validation(let field, _) = error as? LocalStoreError {
            if field == "grams" { return .weightOutOfRange }
            if field == "measuredOn" { return .weightDateOutOfRange }
        }
        return general(error)
    }

    public static func editWeight(_ error: any Error) -> FlowError {
        switch error as? LocalStoreError {
        case .validation(let field, _) where field == "grams": .weightOutOfRange
        case .validation(let field, _) where field == "measuredOn": .weightDateOutOfRange
        case .notFound: .eventGone
        default: general(error)
        }
    }

    public static func general(_ error: any Error) -> FlowError {
        switch error as? LocalStoreError {
        case .validation(let field, let message) where field == "time":
            message.localizedCaseInsensitiveContains("future") ? .timeInFuture : .timeBeforeBirth
        case .validation(_, let message): .rejected(message)
        default: .failed
        }
    }
}
