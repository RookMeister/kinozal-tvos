import ComposableArchitecture
import Defaults
import SwiftUI

@Reducer
struct AppFeature {
    @Reducer
    enum Path {
        case details(DetailsFeature)
        case list(ListFeature)
        case person(PersonFeature)
    }

    /// The pages opened from one section, over it: each section keeps its own, inside the menu, so a move to the left opens
    /// the menu from them too.
    @Reducer
    struct Pages {
        @ObservableState
        struct State: Equatable, Identifiable {
            let id: Tabs
            var path = StackState<Path.State>()
        }

        enum Action {
            case path(StackActionOf<Path>)
        }

        var body: some ReducerOf<Self> {
            Reduce { _, _ in .none }
                .forEach(\.path, action: \.path)
        }
    }

    @Reducer
    enum Destination {
        case signIn(SignInFeature)
    }

    @ObservableState
    struct State: Equatable {
        var selectedTab: Tabs = .home

        var pages = IdentifiedArray(uniqueElements: Tabs.menu.map { Pages.State(id: $0) })
        /// Those of the section on the screen.
        var path: StackState<Path.State> {
            get { pages[id: selectedTab]?.path ?? StackState() }
            set { pages[id: selectedTab]?.path = newValue }
        }

        var home = HomeFeature.State()
        var search = SearchFeature.State()
        var catalog = CatalogFeature.State()
        var collections = CollectionsFeature.State()
        var watchingLater = WatchingLaterFeature.State()
        var bookmarks = BookmarksFeature.State()
        var upcoming = UpcomingFeature.State()
        var seriesUpdates = SeriesUpdatesFeature.State()

        /// Whose history was here last (see `SiteAccount`).
        var account = Defaults[.historyAccount]
        /// Whether what's shown is for someone signed in.
        var isSignedIn = Defaults[.isLoggedIn]
        var isSignOutPresented = false
        var isCheckingPremium = false
        /// Why the last check of the premium didn't work out.
        var premiumError: String?

        @Presents var destination: Destination.State?
        @Presents var alert: AlertState<Action.Alert>?
    }

    enum Action: BindableAction {
        case binding(BindingAction<State>)
        /// Pressed in the menu, maybe the section already on the screen.
        case tabChosen(Tabs)
        /// «Назад» pressed in the menu while a page is open over the section.
        case backFromMenu
        case pages(IdentifiedActionOf<Pages>)
        case home(HomeFeature.Action)
        case search(SearchFeature.Action)
        case catalog(CatalogFeature.Action)
        case collections(CollectionsFeature.Action)
        case watchingLater(WatchingLaterFeature.Action)
        case bookmarks(BookmarksFeature.Action)
        case upcoming(UpcomingFeature.Action)
        case seriesUpdates(SeriesUpdatesFeature.Action)
        case appLaunched
        /// The journal of viewings changed (or was first read): the library follows.
        case journalChanged
        /// The site's address was saved (the first one, or a new one).
        case siteAddressChanged
        /// It refused this Apple TV and doesn't any more.
        case siteOpened
        case routeReceived(AppRoute)
        case signInTapped
        /// Opens a title, list or person on the stack.
        case pushRoute(Destinations)
        /// From the Apple TV's Home Screen: over the sections, in place of the pages and the player that were open.
        case shelfOpened(Destinations)
        case signOutConfirmed
        case loggedOut(Result<Bool, any Error>)
        case loggedInChanged(Bool)
        case checkPremium
        case premiumChecked(Result<PremiumMark, any Error>)
        case destination(PresentationAction<Destination.Action>)
        case alert(PresentationAction<Alert>)

        enum Alert: Equatable {}
    }

    private enum CancelID { case journal, premium }

    @Dependency(\.appRouter) private var appRouter
    @Dependency(\.accountRepository) private var accountRepository
    @Dependency(\.date.now) private var now

    var body: some ReducerOf<Self> {
        BindingReducer()

        Scope(state: \.home, action: \.home) { HomeFeature() }
        Scope(state: \.search, action: \.search) { SearchFeature() }
        Scope(state: \.catalog, action: \.catalog) { CatalogFeature() }
        Scope(state: \.collections, action: \.collections) { CollectionsFeature() }
        Scope(state: \.watchingLater, action: \.watchingLater) { WatchingLaterFeature() }
        Scope(state: \.upcoming, action: \.upcoming) { UpcomingFeature() }
        Scope(state: \.seriesUpdates, action: \.seriesUpdates) { SeriesUpdatesFeature() }
        Scope(state: \.bookmarks, action: \.bookmarks) { BookmarksFeature() }

        Reduce { state, action in
            switch action {
            // Home asks for the library at launch and on every visit: its counts in the sidebar don't wait for its page.
            // At first Home goes on to `reload`, which asks for it too.
            case .home(.onAppear):
                return state.home.categories.needsLoad ? .none : .send(.watchingLater(.refresh(force: false)))

            case .home(.reload):
                return .send(.watchingLater(.refresh(force: true)))

            case let .watchingLater(.updatesLoaded(groups)):
                state.seriesUpdates.seriesUpdates = .data(groups)

                return .none

            case let .upcoming(.feedLoaded(groups)):
                return .send(.watchingLater(.updatesLoaded(groups)))

            // A title's page came in: its schedule is taken from it, without another request.
            case let .pages(.element(tab, .path(.element(id, .details(.detailsLoaded(.success(details))))))):
                guard let movieId = state.pages[id: tab]?.path[id: id]?.details?.id else { return .none }
                let opened = Effect<Action>.send(.upcoming(.pageOpened(movieId, details)))
                guard let number = movieId.id,
                      let place = state.watchingLater.movies.data?.first(where: { $0.watchLaterId.id == number })?.place
                else { return opened }

                return .merge(opened, .send(.watchingLater(.seasonChecked(number, EpisodeSchedule(details.schedule).airing(season: place.season)))))

            case let .home(.delegate(.push(route))):
                return .send(.pushRoute(route))

            case let .watchingLater(.moviesLoaded(.success(movies))), let .watchingLater(.libraryChanged(movies)):
                state.seriesUpdates.watchingIds = Set(movies.compactMap(\.watchLaterId.id))

                return .none

            // A series' last episode (see TitleMark) unmarked on its page puts it back in «Смотрю»; marked, it's sorted on
            // its own again.
            case let .pages(.element(tab, .path(.element(id, .details(.selection(.setWatched(watched, season?, episode?))))))):
                guard let place = EpisodePlace(season: season.seasonId, episode: episode.episodeId),
                      let number = state.pages[id: tab]?.path[id: id]?.details?.id.id,
                      let movie = state.watchingLater.movies.data?.first(where: { $0.watchLaterId.id == number }),
                      movie.place == place, movie.isCaughtUp(airing: Defaults[.seasonsAiring][number])
                else { return .none }

                return .send(.watchingLater(.moveTo(movie, watched ? nil : .watching)))

            // «В закладки» on a title's page: its folder may be the «Буду смотреть» one (see PlannedFolder).
            case .pages(.element(_, .path(.element(_, .details(.bookmarkSaved(_, _, .success(true))))))):
                return .send(.watchingLater(.reloadPlanned))

            case let .pages(.element(_, .path(.element(_, action)))):
                guard let route = action.route else { return .none }

                return .send(.pushRoute(route))

            // The section on the screen, chosen again: back to its own page.
            case let .tabChosen(tab):
                if tab == state.selectedTab { state.path.removeAll() }
                state.selectedTab = tab

                return .none

            case .backFromMenu:
                _ = state.path.popLast()

                return .none

            case let .pushRoute(route):
                state.path.append(Path.State(route))

                return .none

            case let .shelfOpened(route):
                guard SiteAddress.isConfigured, Defaults[.isLoggedIn] else { return .none }
                state.path.removeAll()
                state.path.append(Path.State(route))

                return .none

            case .appLaunched:
                return .merge(
                    .send(.upcoming(.start)),
                    // Paid for days yet: any page of the site tells if that changes.
                    Defaults[.premiumGate] == .open && (Defaults[.premiumPaidUntil] ?? .distantPast) > now.addingTimeInterval(86400) ? .none : .send(.checkPremium),
                    .run { send in
                        for await route in appRouter.routes() {
                            await send(.routeReceived(route))
                        }
                    },
                    .run { _ in
                        // Only once the user has entered the site's address: the placeholder is never asked anything.
                        guard SiteAddress.isConfigured, !Relaunch.isRecent(Defaults[.siteAppVersionAt], for: Relaunch.version, now: .now) else { return }

                        try await BrowsePace.next()
                        // Before the answer: a site without this page isn't asked for it at every launch.
                        Defaults[.siteAppVersionAt] = .now
                        Defaults[.siteAppVersion] = try await accountRepository.getVersion()
                    }
                )

            case .journalChanged:
                return .run { send in
                    let list = await WatchLibrary.current()
                    // Before the site has ever answered there's nothing to show for it yet.
                    guard Defaults[.isLoggedIn], !list.isEmpty else { return }
                    await send(.watchingLater(.libraryChanged(list)), animation: .easeInOut)
                }
                .cancellable(id: CancelID.journal, cancelInFlight: true)

            case .siteAddressChanged:
                // Home asks the new address afresh (with none it showed «Укажите адрес сайта»), and the site's app
                // version for the headers is read from it.
                return .merge(
                    .send(.home(.reload)),
                    .run { _ in
                        guard SiteAddress.isConfigured else { return }

                        let version = try await accountRepository.getVersion()

                        Defaults[.siteAppVersion] = version
                    }
                )

            case .siteOpened:
                return .merge(
                    // On screen, a page that couldn't load tries again itself (see `KPErrorView`).
                    state.selectedTab == .home ? .none : .send(.home(.reload)),
                    .send(.checkPremium),
                    .run { _ in await Connectivity.sendWaitingMarks() }
                )

            case .routeReceived(.signOut):
                guard Defaults[.isLoggedIn] else { return .none }

                state.isSignOutPresented = true

                return .none

            case .routeReceived(.signIn), .signInTapped:
                if case .signIn = state.destination {
                    return .none
                }

                state.destination = .signIn(SignInFeature.State())

                return .none

            case .routeReceived(.premium):
                return .send(.checkPremium)

            case .signOutConfirmed:
                return .run { send in
                    let result = await Result { try await accountRepository.logout() }

                    await send(.loggedOut(result))
                }

            // What the site hasn't heard yet waits for this account to be back (see `SiteAccount`).
            case .loggedOut(.success(true)):
                return .none

            case .loggedOut(.success(false)):
                state.alert = .error()

                return .none

            case let .loggedOut(.failure(error)):
                state.alert = .error(error)

                return .none

            case let .loggedInChanged(isLoggedIn):
                if !isLoggedIn, state.selectedTab.needAccount {
                    state.selectedTab = .home
                }

                // A page left open has the last account's ticks.
                let account = Defaults[.historyAccount]
                if !isLoggedIn || (state.account != nil && state.account != account) {
                    for tab in state.pages.ids { state.pages[id: tab]?.path = StackState() }
                }
                state.account = account
                state.isSignedIn = isLoggedIn
                state.search = SearchFeature.State()
                state.bookmarks = BookmarksFeature.State()

                // Another account's library: nothing is left of the last one's.
                let (history, watchedHere) = (state.watchingLater.history, state.watchingLater.watchedHere)
                state.watchingLater = WatchingLaterFeature.State()
                state.watchingLater.history = history
                state.watchingLater.watchedHere = watchedHere
                state.seriesUpdates = SeriesUpdatesFeature.State()
                Defaults[.seenReleases] = nil
                Defaults[.titleMarks] = [:]
                SiteList.forget()

                // Signed in or out: Home's banner, rows and «Продолжить просмотр» are different now (the site may
                // show some title pages to signed-in viewers only).
                // Signed out, the site isn't asked: its sections only ask to sign in.
                state.isCheckingPremium = false
                state.premiumError = nil
                guard isLoggedIn else { return .cancel(id: CancelID.premium) }

                return .merge(
                    .concatenate(.cancel(id: CancelID.premium), .send(.checkPremium)),
                    .send(.home(.reload))
                )

            // Signed in again over an account already signed in: it may be another one.
            case .destination(.presented(.signIn(.signedIn(.success)))):
                guard Defaults[.isLoggedIn] else { return .none }

                Defaults[.premiumPaidUntil] = nil
                Defaults[.premiumGate] = .unchecked
                state.isCheckingPremium = false

                return .concatenate(.cancel(id: CancelID.premium), .send(.checkPremium))

            case .checkPremium:
                guard Defaults[.isLoggedIn], SiteAddress.isConfigured, !state.isCheckingPremium else { return .none }

                state.isCheckingPremium = true
                state.premiumError = nil

                return .run { send in
                    let result = await Result { try await accountRepository.getPremium() }

                    await send(.premiumChecked(result), animation: .easeInOut)
                }
                .cancellable(id: CancelID.premium, cancelInFlight: true)

            case let .premiumChecked(.success(mark)):
                state.isCheckingPremium = false
                Defaults[.premiumGate] = PremiumRule.gate(Defaults[.premiumGate], mark, paidUntil: Defaults[.premiumPaidUntil], now: now)
                if case let .days(days) = mark {
                    Defaults[.premiumPaidUntil] = PremiumRule.paidUntil(days: days, now: now)
                }

                return .none

            // No answer isn't «no premium»: whoever was let in stays in.
            case let .premiumChecked(.failure(error)):
                state.isCheckingPremium = false
                state.premiumError = error.kpMessage

                return .none

            case .binding, .pages, .home, .search, .catalog, .collections, .watchingLater, .bookmarks, .upcoming, .seriesUpdates, .destination, .alert:
                return .none
            }
        }
        .forEach(\.pages, action: \.pages) { Pages() }
        .ifLet(\.$destination, action: \.destination)
        .ifLet(\.$alert, action: \.alert)
    }
}

extension AppFeature.Path.State: Equatable {}
extension AppFeature.Destination.State: Equatable {}

extension AppFeature.Path.State {
    init(_ route: Destinations) {
        self = switch route {
        case let .details(movie): .details(DetailsFeature.State(movie: movie))
        case let .watch(movie): .details(DetailsFeature.State(movie: movie, autoWatch: true))
        case let .country(country): .list(ListFeature.State(source: .country(country)))
        case let .category(category, movies): .list(ListFeature.State(source: .category(category), firstPage: movies))
        case let .genre(genre): .list(ListFeature.State(source: .genre(genre)))
        case let .collection(collection): .list(ListFeature.State(source: .collection(collection)))
        case let .customList(movies, title): .list(ListFeature.State(source: .movies(movies, title: title)))
        case let .list(list): .list(ListFeature.State(source: .list(list)))
        case let .person(person): .person(PersonFeature.State(person: person))
        }
    }
}

extension AppFeature.Path.Action {
    var route: Destinations? {
        switch self {
        case let .details(.delegate(.push(route))):
            route
        default:
            nil
        }
    }
}
