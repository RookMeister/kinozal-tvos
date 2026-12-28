import ComposableArchitecture
import Defaults
import SwiftUI

@Reducer
struct HomeFeature {
    @ObservableState
    struct State: Equatable {
        var categories: DataState<[Category]> = .idle
        var paginationState: DataPaginationState = .idle

        /// The banner: the first few titles of the first row, with their pages (large poster, description), one
        /// shown at a time, the next every 10 s.
        var hero: [MovieDetailed] = []
        var heroIndex = 0
        /// It was last turned back: the slides move the other way.
        var isHeroBack = false
        /// None of the banner's pages came (signed out, and the site hides those pages from guests): no banner then.
        var heroFailed = false
        /// The banner is off screen: it doesn't turn (nobody sees it).
        var heroHidden = false
        /// What the banner turns through: the trends.
        var slides: [HeroSlide] = []

        /// The first shelf as it was last time, under the same `id` as the fresh one that takes its place.
        fileprivate var saved: Category?
        /// When the site gave the first shelf.
        fileprivate var shelfCame: Date?
        fileprivate var nextPage: Categories?

        /// What Home shows: the saved shelf until the site answers. With nothing saved the shelf waits for the banner, which
        /// would push it down a moment later.
        var shelves: DataState<[Category]> {
            if let saved, categories.isLoading { return .data([saved]) }
            return categories.data != nil && slides.isEmpty && !heroFailed ? .loading : categories
        }
    }

    /// A banner slide: a title's page and what it is to the user («Сейчас в тренде»).
    struct HeroSlide: Equatable, Identifiable {
        let details: MovieDetailed
        let kicker: String

        var id: String { details.movieId }
    }

    enum Action {
        case onAppear
        case reload
        case loadMore(reset: Bool = false)
        case categoryLoaded(Categories, isInitial: Bool, Result<[MovieSimple], any Error>)
        case heroLoaded([MovieDetailed])
        case heroTick
        /// Turned with the remote: 1 to the next slide, -1 to the one before.
        case heroTurned(Int)
        case heroVisible(Bool)
        case delegate(Delegate)

        enum Delegate {
            case push(Destinations)
        }
    }

    private enum CancelID { case load, hero, heroTimer }

    /// How many titles take turns in the banner.
    private static let heroCount = 5
    /// How long each is shown, in seconds.
    static let heroTurn: Double = 10

    @Dependency(\.movieListsRepository) private var movieListsRepository
    @Dependency(\.getMovieDetailsUseCase) private var getMovieDetailsUseCase
    @Dependency(\.continuousClock) private var clock
    @Dependency(\.uuid) private var uuid
    @Dependency(\.date.now) private var now

    var body: some ReducerOf<Self> {
        Reduce { state, action in
            switch action {
            case .onAppear:
                guard state.categories.needsLoad else { return .none }

                return .send(.reload)

            case .reload:
                // At launch only: later the page is asked for anew for a reason, and an old one would hide it.
                let snapshot = state.categories == .idle ? HomeSnapshot.read() : nil
                state.categories = .loading
                state.paginationState = .idle
                state.nextPage = Categories.allCases.first
                state.saved = snapshot.flatMap { snapshot in
                    Categories.allCases.first.map { Category(category: $0, title: $0.localized, movies: snapshot.movies, id: uuid()) }
                }
                state.hero = snapshot?.hero ?? []
                state.slides = []
                state.heroIndex = 0
                state.heroFailed = false

                guard let page = state.nextPage else { return .cancel(id: CancelID.load) }

                // Closed and opened again a moment later: the site has nothing new to say.
                if let snapshot, Relaunch.isRecent(snapshot.came, for: Relaunch.shelf, now: now) {
                    state.shelfCame = snapshot.came
                    return .merge(.cancel(id: CancelID.load), .send(.categoryLoaded(page, isInitial: true, .success(snapshot.movies))), rebuildSlides(&state))
                }
                state.shelfCame = nil

                return .merge(load(page, isInitial: true), rebuildSlides(&state))

            case let .loadMore(reset):
                // Not from the saved shelf: the first page is still on its way.
                guard let page = state.nextPage, state.categories.data != nil, state.paginationState == .idle || reset else { return .none }

                state.paginationState = .loading

                return load(page, isInitial: false)

            case let .categoryLoaded(category, isInitial, result):
                if case .success = result {
                    state.nextPage = Categories.allCases.element(after: category)
                }

                let saved = isInitial ? state.saved : nil
                state.saved = nil
                state.paginationState = state.categories.receivePage(
                    result.map { movies in
                        let movies = saved.map { HomeSnapshot.keepingIds(movies, from: $0.movies) } ?? movies
                        return [Category(category: category, title: category.localized, movies: movies, id: saved?.id ?? uuid())]
                    },
                    isInitial: isInitial
                )

                guard isInitial, case let .success(movies) = result else { return .none }

                if state.shelfCame == nil { state.shelfCame = now }
                let trends = Array(movies.prefix(Self.heroCount))
                return .merge(
                    save(state),
                    // The same titles as last time: their pages needn't be read again.
                    state.hero.map(\.movieId.id) == trends.map(\.movieId.id) ? .none : loadHero(trends, isQuiet: !state.hero.isEmpty),
                    // The shelf has been on screen already and won't ask for the next one itself.
                    saved == nil ? .none : .send(.loadMore())
                )

            case let .heroLoaded(hero):
                state.hero = hero
                state.heroFailed = hero.isEmpty

                return .merge(rebuildSlides(&state), save(state))

            case let .heroVisible(visible):
                guard visible == state.heroHidden else { return .none }

                state.heroHidden = !visible

                // Turning a banner nobody sees would rebuild Home every 10 s while scrolling the rows below.
                return !visible || state.slides.count < 2 ? .cancel(id: CancelID.heroTimer) : heroTimer()

            case .heroTick:
                if !state.heroHidden { turn(by: 1, &state) }

                return .none

            case let .heroTurned(step):
                turn(by: step, &state)

                // Its turn starts now.
                return state.slides.count > 1 ? heroTimer() : .none

            case .delegate:
                return .none
            }
        }
    }

    /// The banner's slides: the trends. The slide on screen stays on screen while it's still there.
    private func rebuildSlides(_ state: inout State) -> Effect<Action> {
        var slides: [HeroSlide] = []
        for movie in state.hero where slides.count <= Self.heroCount && !slides.contains(where: { $0.id == movie.movieId }) {
            slides.append(HeroSlide(details: movie, kicker: "Сейчас в тренде"))
        }

        let current = state.slides.indices.contains(state.heroIndex) ? state.slides[state.heroIndex].id : nil
        state.slides = slides
        if let current, let index = slides.firstIndex(where: { $0.id == current }) {
            state.heroIndex = index
        } else {
            state.heroIndex = min(state.heroIndex, max(0, slides.count - 1))
        }

        return slides.count > 1 && !state.heroHidden ? heroTimer() : .cancel(id: CancelID.heroTimer)
    }

    private func load(_ category: Categories, isInitial: Bool) -> Effect<Action> {
        .run { send in
            let result = await Result { try await movieListsRepository.getMovies(in: category) }

            await send(.categoryLoaded(category, isInitial: isInitial, result), animation: .easeInOut)
        }
        .cancellable(id: CancelID.load, cancelInFlight: true)
    }

    private func save(_ state: State) -> Effect<Action> {
        guard let movies = state.categories.data?.first?.movies, !movies.isEmpty else { return .none }
        let snapshot = HomeSnapshot(site: Defaults[.mirror], movies: movies, hero: state.hero, came: state.shelfCame)

        return .run { _ in snapshot.save() }
    }

    /// The banner's titles one by one: the first shows as soon as its page is in.
    /// - Parameter isQuiet: last time's banner is on screen, and gives way only to a whole new one.
    private func loadHero(_ movies: [MovieSimple], isQuiet: Bool) -> Effect<Action> {
        .run { send in
            var hero: [MovieDetailed] = []

            for (index, movie) in movies.enumerated() {
                // The first at once (it's on screen); the rest at a person's pace, the banner turns every 10 s anyway.
                if index > 0 { try await BrowsePace.next() }
                guard let details = try? await getMovieDetailsUseCase(movieId: movie.movieId) else {
                    // The shelves wait for the first one only.
                    if index == 0, !isQuiet { await send(.heroLoaded([])) }
                    continue
                }

                hero.append(details)

                if hero.count == 1, !isQuiet {
                    await send(.heroLoaded(hero), animation: .easeInOut)
                }
            }

            if isQuiet ? !hero.isEmpty : hero.count != 1 {
                await send(.heroLoaded(hero)) // all of them, or none (then the banner is left out)
            }
        }
        .cancellable(id: CancelID.hero, cancelInFlight: true)
    }

    private func turn(by step: Int, _ state: inout State) {
        guard state.slides.count > 1 else { return }

        state.isHeroBack = step < 0
        state.heroIndex = (state.heroIndex + step + state.slides.count) % state.slides.count
    }

    private func heroTimer() -> Effect<Action> {
        .run { send in
            for await _ in clock.timer(interval: .seconds(Self.heroTurn)) {
                await send(.heroTick)
            }
        }
        .cancellable(id: CancelID.heroTimer, cancelInFlight: true)
    }
}
