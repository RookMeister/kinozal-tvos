import ComposableArchitecture
import SwiftUI

/// «Досмотреть»: the library by its lists. Holding a card down offers to move it, tick it or take it off.
struct LibraryView: View {
    @Bindable var store: StoreOf<WatchingLaterFeature>

    var body: some View {
        LoadedView(state: store.movies) {
            store.send(.reload)
        } content: { _ in
            ScrollView {
                VStack(alignment: .leading, spacing: Metrics.rowGap) {
                    HStack(spacing: 30) {
                        Picker("Список", selection: $store.segment.sending(\.segmentSet)) {
                            Text("Все").tag(WatchingSegment?.none)
                            ForEach(WatchingSegment.allCases) { segment in
                                Text(verbatim: title(segment)).tag(WatchingSegment?.some(segment))
                            }
                        }
                        Picker("Что", selection: $store.filter.sending(\.filterSelected)) {
                            ForEach(WatchingLaterFeature.Filter.allCases) { Text(verbatim: $0.title).tag($0) }
                        }
                    }
                    .pickerStyle(.menu)
                    .focusSection()

                    if store.filtered.isEmpty {
                        EmptyMessage(text: "Здесь пока ничего нет", symbol: "film.stack")
                    } else {
                        LazyVGrid(columns: Metrics.columns, spacing: Metrics.gridGap) {
                            ForEach(store.filtered) { movie in
                                WatchingCard(movie: movie)
                                    .posterMenu(movie.simple) { LibraryMenu(store: store, movie: movie) }
                            }
                        }
                        .focusSection()
                    }
                }
            }
            .scrollClipDisabled()
        }
        .onAppear { store.send(.onAppear) }
    }

    private func title(_ segment: WatchingSegment) -> String {
        store.state.count(segment).map { "\(segment.title) · \($0)" } ?? segment.title
    }
}

/// A library title's own lines in the menu of its poster, here and on Home, and under «Ещё» on its page.
struct LibraryMenu: View {
    let store: StoreOf<WatchingLaterFeature>
    let movie: MovieWatchLater
    /// Not on the title's page: it has a button for that.
    var offersTick = true

    var body: some View {
        if !movie.isFromBookmarks {
            if offersTick { Button(movie.watched ? "Снять отметку «Просмотрено»" : "Отметить просмотренным") { store.send(.switchWatched(movie)) } }
            if !movie.watched {
                ForEach([WatchingSegment.watching, .planned, .dropped]) { segment in
                    if store.segments[movie.watchLaterId] != segment {
                        Button("Перенести в «\(segment.title)»") { store.send(.moveTo(movie, segment)) }
                    }
                }
                if let id = movie.watchLaterId.id, store.overrides[id] != nil {
                    Button("Определять автоматически") { store.send(.moveTo(movie, nil)) }
                }
            }
        }
        Button("Убрать из списка") { store.send(.remove(movie), animation: .easeInOut) }
    }
}
