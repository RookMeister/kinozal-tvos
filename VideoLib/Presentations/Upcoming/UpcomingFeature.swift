import ComposableArchitecture
import Defaults
import Foundation

/// «Скоро выйдет» behind the scenes: while the app is open it looks at the site's «Новые серии» every half an hour and
/// at the pages of awaited titles («Напомнить о выходе»). tvOS has no notifications: what's out is seen on the page.
@Reducer
struct UpcomingFeature {
    @ObservableState
    struct State: Equatable {}

    enum Action {
        case start
        case tick(isFirst: Bool)
        /// The site's «Новые серии», asked for again (Home and the library take them from here).
        case feedLoaded([SeriesUpdateGroup])
        case reminderChecked(String, MovieDetailed)
        /// A title's page was opened: an awaited one that's out has done its job.
        case pageOpened(String, MovieDetailed)
    }

    private static let period: Duration = .seconds(30 * 60)
    /// Leaves the first moments after launch to Home's own requests.
    private static let launchDelay: Duration = .seconds(25)

    @Dependency(\.accountRepository) private var accountRepository
    @Dependency(\.getMovieDetailsUseCase) private var getMovieDetailsUseCase
    @Dependency(\.date.now) private var now

    var body: some ReducerOf<Self> {
        Reduce { _, action in
            switch action {
            case .start:
                return .run { send in
                    try await Task.sleep(for: Self.launchDelay)
                    await send(.tick(isFirst: true))
                    while true {
                        try await Task.sleep(for: Self.period)
                        await send(.tick(isFirst: false))
                    }
                }

            case let .tick(isFirst):
                guard SiteAddress.isConfigured else { return .none }
                let due = !Defaults[.isLoggedIn] ? [] : Defaults[.releaseReminders].filter { $0.isDue(now: now) }
                // At launch Home asks for the feed itself.
                let asksFeed = !isFirst && Defaults[.isLoggedIn]

                return .run { send in
                    if asksFeed, let groups = try? await accountRepository.getSeriesUpdates() {
                        await send(.feedLoaded(groups))
                    }
                    for reminder in due {
                        try await BrowsePace.next()
                        guard let details = try? await getMovieDetailsUseCase(movieId: reminder.id) else { continue }
                        await send(.reminderChecked(reminder.id, details))
                    }
                }

            case let .reminderChecked(id, details):
                guard let index = Defaults[.releaseReminders].firstIndex(where: { $0.id == id }) else { return .none }
                var reminder = Defaults[.releaseReminders][index]
                reminder.releaseDate = details.releaseDate ?? reminder.releaseDate
                reminder.checkedAt = now
                let isOutNow = details.isOut && reminder.availableSince == nil
                if isOutNow { reminder.availableSince = now }
                Defaults[.releaseReminders][index] = reminder
                return .none

            case let .pageOpened(id, details):
                if details.isOut, Defaults[.releaseReminders].contains(where: { $0.id == id }) {
                    Defaults[.releaseReminders].removeAll { $0.id == id }
                }
                return .none

            case .feedLoaded:
                return .none
            }
        }
    }
}
