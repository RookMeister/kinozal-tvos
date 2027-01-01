import ComposableArchitecture
import Defaults
import SwiftUI

/// A title's page: what it is and what to do, the voice-overs and episodes, then the franchise, the cast and similar
/// titles.
struct DetailsView: View {
    @Bindable var store: StoreOf<DetailsFeature>
    /// «Досмотреть», for what its cards offer when held down.
    let library: StoreOf<WatchingLaterFeature>
    @State private var isBelowFold = false
    /// Not a button of the header is left on the screen: only then the title stands over the page.
    @State private var isHeaderGone = false
    /// The poster it was opened from: kept for the whole visit, as another address would leave the page black while it loads.
    @State private var colors: String?

    var body: some View {
        LoadedView(state: store.details) {
            store.send(.reload)
        } content: { details in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Metrics.rowGap) {
                    header(details)
                    if let selection = store.scope(state: \.selection, action: \.selection) {
                        WatchOptionsView(store: selection, popularity: details.voiceActingRating ?? []) { store.send(.episodeTapped($0)) }
                    } else if details.schedule?.isEmpty == false {
                        // Nothing to play yet, but the days are known.
                        ScheduleButton(title: details.nameRussian, schedule: details.schedule ?? [], selection: nil)
                            .focusSection()
                    }
                    DetailsShelves(details: details)
                }
            }
            .scrollClipDisabled()
        }
        .background {
            let details = store.details.data
            ArtBackdrop(
                art: details.map { $0.hposter.isEmpty ? $0.poster : $0.hposter },
                colors: colors ?? store.poster ?? details?.poster,
                isBelowFold: isBelowFold
            )
        }
        .overlay(alignment: .bottomLeading) {
            // The name is known from the poster: it's here at once, about where the page then has it.
            if store.details.data == nil, store.details.error == nil, let title = store.title {
                Text(verbatim: title)
                    .font(.title.bold())
                    .lineLimit(2)
                    .frame(maxWidth: 900, alignment: .leading)
                    .padding(.bottom, 540)
                    .transition(.opacity)
            }
        }
        .overlay(alignment: .top) {
            if isHeaderGone, let details = store.details.data { DetailsTitleBar(title: details.nameRussian).transition(.opacity) }
        }
        .onAppear {
            if colors == nil { colors = CoverCache.shared[store.id.id] ?? store.poster }
            store.send(.onAppear)
        }
        .alert($store.scope(state: \.alert, action: \.alert))
        .onChange(of: store.player?.id) {
            guard let player = store.player else { return }
            PlayerStage.shared.play(player) { [store] in
                store.send(.binding(.set(\.player, nil)))
            } onStop: { [store] stop in
                store.send(.played(stop))
            }
        }
        .fullScreenCover(item: $store.scope(state: \.destination?.folderName, action: \.destination.folderName)) { store in
            FolderNameView(store: store)
        }
    }

    private func header(_ details: MovieDetailed) -> some View {
        ArtHeader { isVisible in
            withAnimation(.easeInOut(duration: 0.5)) { isBelowFold = !isVisible }
        } content: {
            Text(verbatim: details.nameRussian)
                .font(.title.bold())
                .lineLimit(2)
            if let original = details.nameOriginal, !original.isEmpty {
                Text(verbatim: original)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            FactsLine(details: details)
            // Whole behind «О фильме»: on the way to the episodes the remote doesn't stop at it.
            Text(verbatim: details.description)
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(3)
                .frame(maxWidth: 700, alignment: .leading)
            DetailsActions(store: store, library: library, details: details)
                .padding(.top, 12)
        }
        .onScrollVisibilityChange(threshold: 0.05) { isVisible in
            withAnimation(.easeInOut(duration: 0.3)) { isHeaderGone = !isVisible }
        }
    }
}

/// What the page is about, once its own title is scrolled away.
private struct DetailsTitleBar: View {
    let title: String

    var body: some View {
        Text(verbatim: title)
            .font(.headline)
            .lineLimit(1)
            .padding(.bottom, 50)
            .frame(maxWidth: .infinity)
            // What scrolls under it blurs and fades.
            .background {
                Rectangle()
                    .fill(.regularMaterial)
                    .overlay(.black.opacity(0.45))
                    .mask(LinearGradient(stops: [.init(color: .black, location: 0.65), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
                    .ignoresSafeArea()
            }
            .allowsHitTesting(false)
    }
}

/// «Смотреть», the bookmarks and the tick; for a title not out yet, the reminder.
private struct DetailsActions: View {
    let store: StoreOf<DetailsFeature>
    let library: StoreOf<WatchingLaterFeature>
    let details: MovieDetailed

    @Default(.releaseReminders) private var reminders

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if let position = store.selection?.resumePosition, store.selection?.error == nil {
                Label {
                    Text(verbatim: "Остановились на \(position.clock)")
                } icon: {
                    Image(systemName: "clock")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            // Over the buttons: under them is the caption of the one in focus.
            if store.selection == nil {
                Text(verbatim: details.comingSoon ? "Ещё не вышло" : "На сайте этого пока нельзя посмотреть")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 24) {
                if let selection = store.selection {
                    watch(selection)
                } else {
                    let isAwaited = reminders.contains { $0.id == store.id }
                    Button {
                        store.send(.reminderTapped)
                    } label: {
                        Label(isAwaited ? "Не ждать" : "Ждать выхода", systemImage: isAwaited ? "bell.slash" : "bell")
                    }
                    .buttonBorderShape(.capsule)
                }
                if store.bookmarks != nil { bookmarks }
                if let selection = store.selection, selection.isSettled {
                    let isWatched = selection.isTitleWatched
                    Button {
                        store.send(.selection(.setTitleWatched(!isWatched)))
                    } label: {
                        Label(isWatched ? "Просмотрено" : "Отметить просмотренным", systemImage: isWatched ? "checkmark.circle.fill" : "checkmark.circle")
                            .roundIcon()
                    }
                    .buttonBorderShape(.circle)
                    .focusCaption(isWatched ? "Просмотрено" : "Отметить просмотренным")
                }
                AboutButton(details: details)
                if listed != nil || chosenEpisode != nil || isStillAwaited { more }
            }
        }
    }

    @ViewBuilder
    private func watch(_ selection: MovieSelectionFeature.State) -> some View {
        if let error = selection.error {
            Text(verbatim: error.base.kpMessage)
                .foregroundStyle(.secondary)
            Button("Повторить") { store.send(.selection(.retry)) }
        } else if let note = selection.nextEpisodeNote, store.pendingPlay == nil {
            // The last episode out is watched: nothing to press until the next one, the episodes below still play.
            Label {
                Text(verbatim: note.text)
            } icon: {
                Image(systemName: "clock")
            }
            .lineLimit(1)
            .fixedSize()
            .foregroundStyle(.secondary)
            .padding(.horizontal, 40)
            .frame(height: 66)
            .background(.white.opacity(0.12), in: .capsule)
        } else {
            Button {
                store.send(.watchTapped(startOver: false))
            } label: {
                if store.pendingPlay != nil {
                    ProgressView()
                } else {
                    Label(title(selection), systemImage: "play.fill")
                        .bold()
                        .lineLimit(1)
                        // As wide as its words.
                        .fixedSize()
                }
            }
            .buttonBorderShape(.capsule)
            .disabled(store.pendingPlay != nil)
            if selection.resumePosition != nil {
                Button {
                    store.send(.watchTapped(startOver: true))
                } label: {
                    Label("С начала", systemImage: "arrow.counterclockwise")
                        .roundIcon()
                }
                .buttonBorderShape(.circle)
                .focusCaption("С начала")
            }
        }
    }

    /// «Продолжить · 2 сезон, 5 серия»: where in it is said over the buttons, together they make too long a button.
    private func title(_ selection: MovieSelectionFeature.State) -> String {
        let action = selection.resumePosition != nil ? "Продолжить" : "Смотреть"
        guard let season = selection.selectedSeason, let episode = selection.selectedEpisode else { return action }
        // The only season needn't be named.
        let place = selection.seasons?.count == 1 ? nil : HistoryText.numbered(season.seasonId, "сезон")
        return "\(action) · \([place, HistoryText.numbered(episode.episodeId, "серия")].compactMap { $0 }.joined(separator: ", "))"
    }

    /// Its card in «Досмотреть», while there is something left to watch: a watched title isn't offered its lists here
    /// (holding its card down in the library still does).
    private var listed: MovieWatchLater? {
        guard let card = library.movies.data?.first(where: { $0.watchLaterId.id != nil && $0.watchLaterId.id == store.id.id }), !library.state.isTakenOff(card) else { return nil }
        // The page knows of a tick before the library does.
        let isTicked = store.selection?.siteWatched ?? card.watched
        // A film may also be played to its end without the site's tick. A series between episodes is still in progress.
        let isFilmWatched = details.series == nil && store.selection?.isTitleWatched == true
        return isTicked || isFilmWatched ? nil : card
    }

    private var chosenEpisode: (season: MovieSeason, episode: MovieEpisode)? {
        guard let selection = store.selection, selection.isSettled, let season = selection.selectedSeason, let episode = selection.selectedEpisode else { return nil }
        return (season, episode)
    }

    /// It came out and is still waited for: there's no «Не ждать» button any more.
    private var isStillAwaited: Bool { store.selection != nil && reminders.contains { $0.id == store.id } }

    /// What is otherwise found only by holding a card or an episode down.
    private var more: some View {
        Menu {
            if let chosenEpisode, let selection = store.selection {
                let (season, episode) = chosenEpisode
                let isWatched = selection.isWatched(season, episode)
                Section(HistoryText.numbered(episode.episodeId, "серия")) {
                    Button(isWatched ? "Снять отметку «Просмотрено»" : "Отметить просмотренной") {
                        store.send(.selection(.setWatched(!isWatched, season, episode)))
                    }
                }
            }
            if let listed {
                Section("«Досмотреть»") { LibraryMenu(store: library, movie: listed, offersTick: false) }
            }
            if isStillAwaited {
                Button("Не ждать") { store.send(.reminderTapped) }
            }
        } label: {
            Label("Ещё", systemImage: "ellipsis").roundIcon()
        }
        .buttonBorderShape(.circle)
        .focusCaption("Ещё")
    }

    private var bookmarks: some View {
        Menu {
            ForEach(store.bookmarks ?? []) { bookmark in
                Button {
                    store.send(.bookmarkToggled(bookmark))
                } label: {
                    if bookmark.isChecked == true {
                        Label(bookmark.name, systemImage: "checkmark")
                    } else {
                        Text(verbatim: bookmark.name)
                    }
                }
            }
            Button {
                store.send(.newFolderTapped)
            } label: {
                Label("Новая папка", systemImage: "folder.badge.plus")
            }
        } label: {
            Label(store.isBookmarked ? "В закладках" : "В закладки", systemImage: store.isBookmarked ? "bookmark.fill" : "bookmark")
                .roundIcon()
        }
        .buttonBorderShape(.circle)
        .focusCaption(store.isBookmarked ? "В закладках" : "В закладки")
    }
}

private extension View {
    func focusCaption(_ text: String) -> some View { modifier(FocusCaption(text: text)) }
}

/// What a button without words does, said under it while it's in focus.
private struct FocusCaption: ViewModifier {
    let text: String

    @FocusState private var isFocused: Bool

    func body(content: Content) -> some View {
        content
            .focused($isFocused)
            .overlay(alignment: .bottom) {
                Text(verbatim: text)
                    .font(.caption2.weight(.medium))
                    .fixedSize()
                    // Clear of the button, which grows in focus.
                    .alignmentGuide(.bottom) { $0[.top] - 14 }
                    .opacity(isFocused ? 1 : 0)
                    .animation(.easeOut(duration: 0.2), value: isFocused)
                    .accessibilityHidden(true)
            }
    }
}

/// The whole description and the facts.
private struct AboutButton: View {
    let details: MovieDetailed

    @State private var isShown = false

    var body: some View {
        Button {
            isShown = true
        } label: {
            Label("О фильме", systemImage: "info").roundIcon()
        }
        .buttonBorderShape(.circle)
        .focusCaption("О фильме")
        .fullScreenCover(isPresented: $isShown) {
            ScrollView {
                VStack(alignment: .leading, spacing: 30) {
                    Text(verbatim: details.nameRussian).font(.title2.bold())
                    Text(verbatim: details.description)
                        .font(.body)
                    ForEach(facts, id: \.self) { Text(verbatim: $0).font(.callout).foregroundStyle(.secondary) }
                }
                .frame(maxWidth: 1100, alignment: .leading)
                .frame(maxWidth: .infinity)
                // Scrolled by the remote only when something in it takes the focus.
                .focusable()
            }
            .coverBackground()
        }
    }

    private var facts: [String] {
        [
            details.slogan.map { "Слоган: \($0)" },
            details.releaseDate.map { "Дата выхода: \($0)" },
            details.countries.map { "Страна: \($0.map(\.name).joined(separator: ", "))" },
            details.genres.map { "Жанр: \($0.map(\.name).joined(separator: ", "))" },
        ].compactMap { $0 }
    }
}

/// Under the episodes: where to go from here.
private struct DetailsShelves: View {
    let details: MovieDetailed

    @Default(.titleMarks) private var titleMarks
    @Environment(\.kpWatchHistory) private var history
    @Environment(\.openRoute) private var openRoute

    private static let photo = CGSize(width: 200, height: 200)

    var body: some View {
        if let franchise = details.franchise, franchise.count > 1 {
            ShelfRow(title: "Франшиза", items: franchise) { part in
                Button {
                    if let id = part.franchiseId { openRoute(.details(MovieSimple(movieId: id, name: part.name))) }
                } label: {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(verbatim: part.name)
                            .lineLimit(2)
                        Text(verbatim: part.current ? "\(part.year) · вы здесь" : part.year)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        let status = watchedStatus(part)
                        Label {
                            Text(verbatim: status.watched ? WatchedStatus.text(status.date) : "Не просмотрено")
                        } icon: {
                            Image(systemName: status.watched ? "checkmark.circle.fill" : "circle")
                        }
                        .font(.caption)
                        .foregroundStyle(status.watched ? .primary : .secondary)
                        .lineLimit(1)
                    }
                    .frame(width: 380, height: 180, alignment: .leading)
                    .padding(24)
                }
                .buttonStyle(.card)
                .disabled(part.current || part.franchiseId == nil)
            }
        }
        if !details.watchAlsoMovies.isEmpty {
            ShelfRow(title: "Похожее", items: details.watchAlsoMovies) { PosterCard(movie: $0).posterMenu($0) }
        }
        people("Режиссёры", details.producer)
        people("В ролях", details.actors)
        links("Жанры и страны", (details.genres ?? []).map(PageLink.init) + (details.countries ?? []).map(PageLink.init))
        links("В списках", (details.lists ?? []).map(PageLink.init))
        links("Подборки", (details.collections ?? []).map(PageLink.init))
    }

    private func watchedStatus(_ part: MovieFranchisePart) -> WatchedStatus {
        // This title's own line may have no address.
        let id = part.current ? details.movieId.id : part.franchiseId?.id
        return WatchedStatus(mark: id.flatMap { titleMarks[$0] }, history: history[id])
    }

    @ViewBuilder
    private func links(_ title: String, _ links: [PageLink]) -> some View {
        if !links.isEmpty {
            ShelfRow(title: title, items: links) { link in
                Button(link.title) { openRoute(link.route) }
                    .font(.callout)
                    .buttonBorderShape(.capsule)
            }
        }
    }

    @ViewBuilder
    private func people(_ title: String, _ people: [PersonSimple]?) -> some View {
        if let people, !people.isEmpty {
            ShelfRow(title: title, items: people) { person in
                Button {
                    openRoute(.person(person))
                } label: {
                    SiteImage(url: person.photo, size: Self.photo, alignment: .top)
                        .clipShape(.circle)
                        .hoverEffect(.highlight)
                    Text(verbatim: person.name)
                        .font(.caption.weight(.medium))
                        .lineLimit(2)
                        .frame(width: Self.photo.width)
                }
                .buttonStyle(.borderless)
                .buttonBorderShape(.circle)
            }
        }
    }
}

/// A genre, a country, a list or a collection the title is in.
private struct PageLink: Identifiable {
    let id: UUID
    let title: String
    let route: Destinations

    init(_ genre: MovieGenre) {
        id = genre.id
        title = genre.name
        route = .genre(genre)
    }

    init(_ country: MovieCountry) {
        id = country.id
        title = country.name
        route = .country(country)
    }

    init(_ collection: MoviesCollection) {
        id = collection.id
        title = collection.name
        route = .collection(collection)
    }

    /// «Лучшие детективы · 12 место».
    init(_ list: MovieList) {
        id = list.id
        title = list.moviePosition.map { "\(list.name) · \($0) место" } ?? list.name
        route = .list(list)
    }
}
