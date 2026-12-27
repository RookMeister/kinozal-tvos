import ComposableArchitecture
import Defaults
import SwiftUI

/// A title's page: what it is and what to do, the voice-overs and episodes, then the franchise, the cast and similar
/// titles.
struct DetailsView: View {
    @Bindable var store: StoreOf<DetailsFeature>
    @State private var isBelowFold = false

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
        .background {
            let details = store.details.data
            ArtBackdrop(
                art: details.map { $0.hposter.isEmpty ? $0.poster : $0.hposter },
                colors: store.poster ?? details?.poster,
                isBelowFold: isBelowFold
            )
        }
        .onAppear { store.send(.onAppear) }
        .alert($store.scope(state: \.alert, action: \.alert))
        .fullScreenCover(item: $store.player) { PlayerView(data: $0) }
        .fullScreenCover(item: $store.scope(state: \.destination?.folderName, action: \.destination.folderName)) { store in
            FolderNameView(store: store)
        }
    }

    private func header(_ details: MovieDetailed) -> some View {
        ArtHeader { isVisible in
            withAnimation { isBelowFold = !isVisible }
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
            Text(verbatim: details.factsLine)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
            DetailsActions(store: store, details: details)
                .padding(.vertical, 12)
            // Under the buttons: the page opens with the focus on the first thing in it, and that's «Смотреть».
            DescriptionButton(details: details)
        }
    }
}

/// «Смотреть», the bookmarks and the tick; for a title not out yet, the reminder.
private struct DetailsActions: View {
    let store: StoreOf<DetailsFeature>
    let details: MovieDetailed

    @Default(.releaseReminders) private var reminders

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if let note = store.selection?.nextEpisodeNote, store.selection?.error == nil {
                Label {
                    Text(verbatim: note.text)
                } icon: {
                    Image(systemName: "calendar")
                }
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
                }
                if store.bookmarks != nil { bookmarks }
                if let selection = store.selection, selection.isSettled {
                    let isWatched = selection.isTitleWatched
                    Button {
                        store.send(.selection(.setTitleWatched(!isWatched)))
                    } label: {
                        Label(isWatched ? "Просмотрено" : "Отметить просмотренным", systemImage: isWatched ? "checkmark.circle.fill" : "checkmark.circle")
                            .labelStyle(.iconOnly)
                    }
                    .buttonBorderShape(.circle)
                }
            }
            if store.selection == nil {
                Text(verbatim: details.comingSoon ? "Ещё не вышло" : "На сайте этого пока нельзя посмотреть")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private func watch(_ selection: MovieSelectionFeature.State) -> some View {
        if let error = selection.error {
            Text(verbatim: error.base.kpMessage)
                .foregroundStyle(.secondary)
            Button("Повторить") { store.send(.selection(.retry)) }
        } else {
            Button {
                store.send(.watchTapped(startOver: false))
            } label: {
                if store.pendingPlay != nil {
                    ProgressView()
                } else {
                    Label(title(selection), systemImage: "play.fill").bold()
                }
            }
            .disabled(store.pendingPlay != nil)
            if selection.resumePosition != nil {
                Button {
                    store.send(.watchTapped(startOver: true))
                } label: {
                    Label("С начала", systemImage: "arrow.counterclockwise")
                        .labelStyle(.iconOnly)
                }
                .buttonBorderShape(.circle)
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
                .labelStyle(.iconOnly)
        }
        .buttonBorderShape(.circle)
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
                .lineLimit(3)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.plain)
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
