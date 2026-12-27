import ComposableArchitecture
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

        fileprivate var nextPage: Categories?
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
        case heroMoved(Int)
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

    var body: some ReducerOf<Self> {
        Reduce { state, action in
            switch action {
            case .onAppear:
                guard state.categories.needsLoad else { return .none }

                return .send(.reload)

            case .reload:
                state.categories = .loading
                state.paginationState = .idle
                state.nextPage = Categories.allCases.first
                state.hero = []
                state.slides = []
                state.heroIndex = 0
                state.heroFailed = false

                guard let page = state.nextPage else { return .cancel(id: CancelID.load) }

                return load(page, isInitial: true)

            case let .loadMore(reset):
                guard let page = state.nextPage, state.paginationState == .idle || reset else { return .none }

                state.paginationState = .loading

                return load(page, isInitial: false)

            case let .categoryLoaded(category, isInitial, result):
                if case .success = result {
                    state.nextPage = Categories.allCases.element(after: category)
                }

                state.paginationState = state.categories.receivePage(
                    result.map { [Category(category: category, title: category.localized, movies: $0, id: uuid())] },
                    isInitial: isInitial
                )

                if isInitial, state.hero.isEmpty, case let .success(movies) = result {
                    return loadHero(Array(movies.prefix(Self.heroCount)))
                }

                return .none

            case let .heroLoaded(hero):
                state.hero = hero
                state.heroFailed = hero.isEmpty

                return rebuildSlides(&state)

            case let .heroVisible(visible):
                guard visible == state.heroHidden else { return .none }

                state.heroHidden = !visible

                // Turning a banner nobody sees would rebuild Home every 10 s while scrolling the rows below.
                return !visible || state.slides.count < 2 ? .cancel(id: CancelID.heroTimer) : heroTimer()

            case .heroTick:
                guard !state.heroHidden else { return .none }

                return turn(by: 1, &state)

            case let .heroTurned(step):
                // Its turn starts now.
                return .merge(turn(by: step, &state), state.slides.count > 1 ? heroTimer() : .none)

            case let .heroMoved(step):
                guard !state.slides.isEmpty else { return .none }

                state.heroIndex = (state.heroIndex + step + state.slides.count) % state.slides.count

                return .none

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

    /// The banner's titles one by one: the first shows as soon as its page is in.
    private func loadHero(_ movies: [MovieSimple]) -> Effect<Action> {
        .run { send in
            var hero: [MovieDetailed] = []

            for (index, movie) in movies.enumerated() {
                // The first at once (it's on screen); the rest at a person's pace, the banner turns every 10 s anyway.
                if index > 0 { try await BrowsePace.next() }
                guard let details = try? await getMovieDetailsUseCase(movieId: movie.movieId) else { continue }

                hero.append(details)

                if hero.count == 1 {
                    await send(.heroLoaded(hero), animation: .easeInOut)
                }
            }

            if hero.count != 1 {
                await send(.heroLoaded(hero)) // all of them, or none (then the banner is left out)
            }
        }
        .cancellable(id: CancelID.hero, cancelInFlight: true)
    }

    private func turn(by step: Int, _ state: inout State) -> Effect<Action> {
        guard state.slides.count > 1 else { return .none }

        let turns = state.isHeroBack != (step < 0)
        state.isHeroBack = step < 0

        return .run { send in
            // The slide on screen first learns which way to leave.
            if turns { try await clock.sleep(for: .milliseconds(50)) }
            await send(.heroMoved(step), animation: .easeInOut(duration: 0.7))
        }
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
