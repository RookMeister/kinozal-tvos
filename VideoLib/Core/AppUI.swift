import Observation

/// What the main screen is told at launch: that the history didn't open.
@Observable
@MainActor
final class AppUI {
    static let shared = AppUI()

    var historyTrouble: HistoryTrouble?
}
