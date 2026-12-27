import ComposableArchitecture
import Foundation

/// The site's first rows, one after another.
@Reducer
struct HomeFeature {
    @ObservableState
    struct State: Equatable {
        var categories: DataState<[Category]> = .idle
    }

    enum Action {
        case onAppear
        case reload
        case loaded(Categories, Result<[MovieSimple], any Error>)
    }

    private enum CancelID { case load }

    private static let rows: [Categories] = [.hot, .watchingNow, .newest]

    @Dependency(\.movieListsRepository) private var movieListsRepository
    @Dependency(\.uuid) private var uuid

    var body: some ReducerOf<Self> {
        Reduce { state, action in
            switch action {
            case .onAppear:
                return state.categories.needsLoad ? .send(.reload) : .none

            case .reload:
                state.categories = .loading
                return .run { send in
                    for (index, row) in Self.rows.enumerated() {
                        // At a person's pace: the site closes itself to those who ask too often.
                        if index > 0 { try await BrowsePace.next() }
                        let result = await Result { try await movieListsRepository.getMovies(in: row) }
                        await send(.loaded(row, result))
                        if case .failure = result { return }
                    }
                }
                .cancellable(id: CancelID.load, cancelInFlight: true)

            case let .loaded(row, .success(movies)):
                state.categories.append([Category(category: row, title: row.localized, movies: movies, id: uuid())])
                return .none

            case let .loaded(_, .failure(error)):
                // The rows already here stay.
                if state.categories.data == nil { state.categories = .error(error) }
                return .none
            }
        }
    }
}
