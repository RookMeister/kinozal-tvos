import ComposableArchitecture
import Defaults
import SwiftUI

@Reducer
struct DetailsFeature {
    @Reducer
    enum Destination {
        case folderName(FolderNameFeature)
    }

    @ObservableState
    struct State: Equatable {
        let id: String
        let title: String?
        /// The card's poster: the page shows it at once, before the title's own page is in.
        let poster: String?
        /// The card it was opened from (see `PosterGrowth`).
        let card: UUID

        var details: DataState<MovieDetailed> = .idle
        /// КиноЗал: SiteRevision when the page came in: shown again after the app changed something on the site, it
        /// asks again for what the site keeps (the bookmarks, the tick, the places).
        var siteRevision = 0
        /// Start playing as soon as the page and its stream are in («Смотреть» on Home's banner).
        var autoWatch: Bool
        /// «Смотреть» or an episode was pressed before its stream was in: it plays once it is.
        var pendingPlay: PendingPlay?
        /// When the buttons came up. A press right after was meant for the page before them: the focus lands on «Смотреть»
        /// by itself, and a second press on the card, while the page was still loading, would start the film.
        fileprivate var shownAt: Date?
        /// What the player is showing over the page.
        var player: PlayerData?

        /// The voice-over, season and episode chosen on the page itself, with the stream already fetched, so
        /// «Смотреть» and an episode's tile start playback in one press.
        var selection: MovieSelectionFeature.State?

        /// Your bookmark folders (signed in), the ones it's in ticked; nil until they're in.
        var bookmarks: [Bookmark]?
        /// They have answered (or failed, or there's no account).
        var bookmarksReady = false
        /// In any of them: «В закладках» on the button.
        var isBookmarked: Bool { bookmarks?.contains { $0.isChecked == true } == true }

        @Presents var alert: AlertState<Action.Alert>?
        @Presents var destination: Destination.State?

        init(movie: MovieSimple, autoWatch: Bool = false) {
            id = movie.movieId
            title = movie.name
            poster = movie.poster
            card = movie.id
            self.autoWatch = autoWatch
        }

        var movieId: String {
            details.data?.movieId ?? id
        }
    }

    struct PendingPlay: Equatable {
        let startOver: Bool
    }

    enum Action: BindableAction {
        case binding(BindingAction<State>)
        case onAppear
        case reload
        case detailsLoaded(Result<MovieDetailed, any Error>)
        case selection(MovieSelectionFeature.Action)
        /// Plays what's chosen (`startOver`: «С начала»).
        case watchTapped(startOver: Bool)
        case episodeTapped(MovieEpisode)
        /// The player is closed, or went on in the corner: the episode that was on last (nil: a film).
        case played(MovieSelectionFeature.Stop?)
        case bookmarkStateLoaded(Result<[Bookmark], any Error>)
        /// A folder in «В закладки»: puts the title in it or takes it out.
        case bookmarkToggled(Bookmark)
        case bookmarkSaved(Bookmark, isAdded: Bool, Result<Bool, any Error>)
        case newFolderTapped
        /// «Напомнить о выходе», on and off: it's on «Скоро выйдет» then.
        case reminderTapped
        case push(Destinations)
        case delegate(Delegate)
        case alert(PresentationAction<Alert>)
        case destination(PresentationAction<Destination.Action>)

        enum Alert: Equatable {}

        enum Delegate {
            case push(Destinations)
        }
    }

    private enum CancelID { case load, bookmarks }

    /// How long after the buttons come up a press isn't taken for one on them.
    private static let settling: TimeInterval = 0.8

    @Dependency(\.getMovieDetailsUseCase) private var getMovieDetailsUseCase
    @Dependency(\.movieDetailsRepository) private var movieDetailsRepository
    @Dependency(\.accountRepository) private var accountRepository
    @Dependency(\.date.now) private var now

    var body: some ReducerOf<Self> {
        BindingReducer()

        Reduce { state, action in
            switch action {
            // Out of the player: the page moves on to where you are now.
            case let .played(stop):
                return .send(.selection(.played(stop)))

            case .binding:
                return .none

            case .onAppear:
                guard state.details.needsLoad else {
                    guard state.details.data != nil, state.siteRevision != SiteRevision.current else { return .none }
                    state.siteRevision = SiteRevision.current
                    return .merge(loadBookmarkState(state), .send(.selection(.refreshSite)))
                }

                return .send(.reload)

            case .reload:
                state.details = .loading
                state.selection = nil
                state.bookmarksReady = !Defaults[.isLoggedIn]

                // The page and the folders at once: the buttons come together.
                return .merge(
                    .run { [id = state.id] send in
                        let result = await Result { try await getMovieDetailsUseCase(movieId: id) }

                        await send(.detailsLoaded(result), awaitingAnimation: .smooth(duration: 0.55))
                    }
                    .cancellable(id: CancelID.load, cancelInFlight: true),
                    loadBookmarkState(state)
                )

            case let .detailsLoaded(.success(details)):
                state.details = .data(details)
                state.siteRevision = SiteRevision.current
                state.shownAt = now

                guard details.available, details.voiceActing?.isEmpty == false else {
                    state.autoWatch = false
                    return .none
                }

                // It starts from this very page rather than fetching it again.
                state.selection = MovieSelectionFeature.State(id: state.movieId, isEmbedded: true, details: details)
                if state.autoWatch { state.pendingPlay = PendingPlay(startOver: false) }
                state.autoWatch = false

                return .send(.selection(.onAppear))

            case let .bookmarkStateLoaded(.success(bookmarks)):
                state.bookmarks = bookmarks
                state.bookmarksReady = true

                return .none

            case .bookmarkStateLoaded(.failure):
                state.bookmarksReady = true

                return .none

            case let .watchTapped(startOver):
                guard isSettled(state) else { return .none }

                state.pendingPlay = PendingPlay(startOver: startOver)

                guard state.selection?.error == nil else { return .send(.selection(.retry)) }

                return playWhenReady(&state)

            case let .episodeTapped(episode):
                guard isSettled(state) else { return .none }

                state.pendingPlay = PendingPlay(startOver: false)

                guard episode != state.selection?.selectedEpisode else {
                    return state.selection?.error == nil ? playWhenReady(&state) : .send(.selection(.retry))
                }

                return .send(.selection(.binding(.set(\.selectedEpisode, episode))))

            // Another choice instead: it waits to be played.
            case .selection(.binding(\.selectedActing)), .selection(.binding(\.selectedSeason)):
                state.pendingPlay = nil

                return .none

            // The selection has already taken it in (see `ifLet`).
            case .selection:
                return playWhenReady(&state)

            case let .detailsLoaded(.failure(error)):
                state.details = .error(error)

                return .none

            case let .bookmarkToggled(bookmark):
                guard let movieId = state.movieId.id ?? state.id.id else { return .none }
                let isChecked = bookmark.isChecked ?? false

                return .run { send in
                    let result = await Result {
                        if isChecked {
                            try await accountRepository.removeFromBookmarks(movies: [movieId], bookmarkUserCategory: bookmark.bookmarkId)
                        } else {
                            try await accountRepository.addToBookmarks(movieId: movieId, bookmarkUserCategory: bookmark.bookmarkId)
                        }
                    }

                    await send(.bookmarkSaved(bookmark, isAdded: !isChecked, result), animation: .smooth(duration: 0.3))
                }

            case let .bookmarkSaved(bookmark, isAdded, .success(success)):
                guard success, let index = state.bookmarks?.firstIndex(where: { $0.bookmarkId == bookmark.bookmarkId }) else { return .none }
                if isAdded { state.bookmarks?[index] += 1 } else { state.bookmarks?[index] -= 1 }

                return .none

            case let .bookmarkSaved(_, _, .failure(error)):
                state.alert = .error(error)

                return .none

            case .newFolderTapped:
                state.destination = .folderName(FolderNameFeature.State())

                return .none

            // A folder made from a title's page is for that title.
            case let .destination(.presented(.folderName(.saved(.success(created))))):
                let folder = Bookmark(bookmarkId: created.bookmarkId, name: created.name, count: 0, isChecked: false)
                state.bookmarks = (state.bookmarks ?? []) + [folder]

                return .send(.bookmarkToggled(folder))

            case .reminderTapped:
                guard let details = state.details.data else { return .none }
                if Defaults[.releaseReminders].contains(where: { $0.id == state.id }) {
                    Defaults[.releaseReminders].removeAll { [id = state.id] in $0.id == id }
                    return .none
                }
                Defaults[.releaseReminders].append(ReleaseReminder(details, movieId: state.id, now: now))

                return .none

            case let .push(route):
                return .send(.delegate(.push(route)))

            case .alert, .destination, .delegate:
                return .none
            }
        }
        .ifLet(\.$alert, action: \.alert)
        .ifLet(\.$destination, action: \.destination)
        .ifLet(\.selection, action: \.selection) {
            MovieSelectionFeature()
        }
    }

    private func isSettled(_ state: State) -> Bool {
        state.shownAt.map { now.timeIntervalSince($0) > Self.settling } ?? true
    }

    /// Opens the player once the stream of what's chosen is in, or says why it can't.
    private func playWhenReady(_ state: inout State) -> Effect<Action> {
        guard let pending = state.pendingPlay, let selection = state.selection, state.player == nil else { return .none }

        if let data = selection.playerData(startOver: pending.startOver) {
            state.pendingPlay = nil
            state.player = data
        } else if let error = selection.error {
            state.pendingPlay = nil
            state.alert = .error(message: error.base.kpMessage)
        } else if let movie = selection.movie {
            state.pendingPlay = nil
            state.alert = .error(message: movie.needPremium ? "В этой озвучке можно смотреть только с Premium." : "Для этого видео нет доступного качества.")
        }

        return .none
    }

    /// Your folders and whether it's in them, asked for once the page is in (and again after a change).
    private func loadBookmarkState(_ state: State) -> Effect<Action> {
        guard Defaults[.isLoggedIn] else { return .none }

        return .run { [id = state.id] send in
            let result = await Result { try await movieDetailsRepository.getMovieBookmarks(movieId: id) }

            await send(.bookmarkStateLoaded(result), animation: .smooth(duration: 0.3))
        }
        .cancellable(id: CancelID.bookmarks, cancelInFlight: true)
    }
}

extension DetailsFeature.Destination.State: Equatable {}
