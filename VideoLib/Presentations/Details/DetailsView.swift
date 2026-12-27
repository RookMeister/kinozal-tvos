import ComposableArchitecture
import Defaults
import SwiftUI

/// A title's page: what it is and what to do, the voice-overs and episodes, then the franchise, the cast and similar
/// titles.
struct DetailsView: View {
    @Bindable var store: StoreOf<DetailsFeature>

    var body: some View {
        LoadedView(state: store.details) {
            store.send(.reload)
        } content: { details in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Metrics.rowGap) {
                    header(details)
                    if let selection = store.scope(state: \.selection, action: \.selection) {
                        WatchOptionsView(store: selection, popularity: details.voiceActingRating ?? []) { store.send(.episodeTapped($0)) }
                    }
                    DetailsShelves(details: details)
                }
            }
            .scrollClipDisabled()
        }
        .background { backdrop }
        .onAppear { store.send(.onAppear) }
        .alert($store.scope(state: \.alert, action: \.alert))
        .fullScreenCover(item: $store.player) { PlayerView(data: $0) }
        .fullScreenCover(item: $store.scope(state: \.destination?.folderName, action: \.destination.folderName)) { store in
            FolderNameView(store: store)
        }
    }

    /// The poster, blurred over the whole screen.
    private var backdrop: some View {
        SiteImage(url: store.poster ?? store.details.data?.poster, size: Metrics.poster)
            .scaleEffect(9)
            .blur(radius: 60)
            .overlay(.black.opacity(0.6))
            .ignoresSafeArea()
            .accessibilityHidden(true)
    }

    private func header(_ details: MovieDetailed) -> some View {
        HStack(alignment: .top, spacing: 60) {
            SiteImage(url: details.hposter.isEmpty ? details.poster : details.hposter, size: CGSize(width: 380, height: 560))
                .clipShape(.rect(cornerRadius: 20))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 20) {
                Text(verbatim: details.nameRussian)
                    .font(.title.bold())
                    .lineLimit(3)
                if let original = details.nameOriginal, !original.isEmpty {
                    Text(verbatim: original)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Text(verbatim: details.factsLine)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                DetailsActions(store: store, details: details)
                    .padding(.vertical, 10)
                DescriptionButton(details: details)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .focusSection()
    }
}

/// «Смотреть», the bookmarks and the tick; for a title not out yet, the reminder.
private struct DetailsActions: View {
    let store: StoreOf<DetailsFeature>
    let details: MovieDetailed

    @Default(.releaseReminders) private var reminders

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 24) {
                if let selection = store.selection {
                    watch(selection)
                } else {
                    Text(verbatim: details.comingSoon ? "Ещё не вышло" : "На сайте этого пока нельзя посмотреть")
                        .foregroundStyle(.secondary)
                    let isAwaited = reminders.contains { $0.id == store.id }
                    Button {
                        store.send(.reminderTapped)
                    } label: {
                        Label(isAwaited ? "Не ждать" : "Ждать выхода", systemImage: isAwaited ? "bell.slash" : "bell")
                    }
                }
            }
            HStack(spacing: 24) {
                if store.bookmarks != nil { bookmarks }
                if let selection = store.selection, selection.isSettled {
                    let isWatched = selection.isTitleWatched
                    Button {
                        store.send(.selection(.setTitleWatched(!isWatched)))
                    } label: {
                        Label(isWatched ? "Просмотрено" : "Отметить просмотренным", systemImage: isWatched ? "checkmark.circle.fill" : "checkmark.circle")
                    }
                }
            }
            .font(.caption)
        }
    }

    @ViewBuilder
    private func watch(_ selection: MovieSelectionFeature.State) -> some View {
        if let error = selection.error {
            Text(verbatim: error.base.kpMessage)
                .foregroundStyle(.secondary)
            Button("Повторить") { store.send(.selection(.retry)) }
        } else {
            if let note = selection.nextEpisodeNote {
                Label {
                    Text(verbatim: note.text)
                } icon: {
                    Image(systemName: "calendar")
                }
                .foregroundStyle(.secondary)
            }
            Button {
                store.send(.watchTapped(startOver: false))
            } label: {
                if store.pendingPlay != nil {
                    ProgressView()
                } else {
                    Label(title(selection), systemImage: "play.fill")
                }
            }
            .disabled(store.pendingPlay != nil)
            if selection.resumePosition != nil {
                Button {
                    store.send(.watchTapped(startOver: true))
                } label: {
                    Label("С начала", systemImage: "arrow.counterclockwise")
                }
            }
        }
    }

    /// «Продолжить с 12:34 · 2 сезон, 5 серия».
    private func title(_ selection: MovieSelectionFeature.State) -> String {
        let action = selection.resumePosition.map { "Продолжить с \($0.clock)" }
            ?? (selection.nextEpisodeNote == nil ? "Смотреть" : "Пересмотреть")
        guard let season = selection.selectedSeason, let episode = selection.selectedEpisode else { return action }
        return "\(action) · \(HistoryText.numbered(season.seasonId, "сезон")), \(HistoryText.numbered(episode.episodeId, "серия"))"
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
        }
    }
}

/// The description, cut short; pressed, all of it and the facts.
private struct DescriptionButton: View {
    let details: MovieDetailed

    @State private var isShown = false

    var body: some View {
        Button {
            isShown = true
        } label: {
            Text(verbatim: details.description)
                .font(.callout)
                .lineLimit(5)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
        }
        .buttonStyle(.card)
        .fullScreenCover(isPresented: $isShown) {
            ScrollView {
                VStack(alignment: .leading, spacing: 30) {
                    Text(verbatim: details.nameRussian).font(.title2.bold())
                    Text(verbatim: details.description)
                    ForEach(facts, id: \.self) { Text(verbatim: $0).foregroundStyle(.secondary) }
                }
                .frame(maxWidth: 1300, alignment: .leading)
                .frame(maxWidth: .infinity)
                // Scrolled by the remote only when something in it takes the focus.
                .focusable()
            }
            .background(.background)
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

    @Environment(\.openRoute) private var openRoute

    private static let photo = CGSize(width: 200, height: 260)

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
                    }
                    .frame(width: 380, height: 130, alignment: .leading)
                    .padding(24)
                }
                .buttonStyle(.card)
                .disabled(part.current || part.franchiseId == nil)
            }
        }
        people("Режиссёры", details.producer)
        people("В ролях", details.actors)
        if !details.watchAlsoMovies.isEmpty {
            ShelfRow(title: "Похожее", items: details.watchAlsoMovies) { PosterCard(movie: $0) }
        }
        links
    }

    @ViewBuilder
    private func people(_ title: String, _ people: [PersonSimple]?) -> some View {
        if let people, !people.isEmpty {
            ShelfRow(title: title, items: people) { person in
                Button {
                    openRoute(.person(person))
                } label: {
                    SiteImage(url: person.photo, size: Self.photo)
                    Text(verbatim: person.name)
                        .font(.caption)
                        .lineLimit(2)
                        .frame(width: Self.photo.width)
                }
                .buttonStyle(.borderless)
            }
        }
    }

    /// Its genres, countries, lists and collections.
    @ViewBuilder
    private var links: some View {
        if !related.isEmpty {
            ShelfRow(title: "Ещё такое", items: related) { item in
                Button(item.name) { openRoute(item.id) }
            }
        }
    }

    private var related: [Related] {
        var related: [Related] = []
        for genre in details.genres ?? [] { related.append(Related(genre)) }
        for country in details.countries ?? [] { related.append(Related(country)) }
        for list in details.lists ?? [] { related.append(Related(list)) }
        for collection in details.collections ?? [] { related.append(Related(collection)) }
        return related
    }

    private struct Related: Identifiable {
        let id: Destinations
        let name: String

        init(_ item: some Named) {
            id = .fromNamed(item)
            name = item.name
        }
    }
}
