import BabyTabsCore
import SwiftUI

extension FlowError {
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
        case .timeInFuture: "The time can't be in the future."
        case .timeBeforeBirth: "The time can't be before the birth date."
        case .endBeforeStart: "Woke up must be after fell asleep."
        case .endInFuture: "Woke up can't be in the future."
        case .sleepTooLong: "A sleep can't be longer than 24 hours."
        case .sleepOverlaps: "This overlaps another sleep."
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
