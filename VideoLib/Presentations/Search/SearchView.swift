import ComposableArchitecture
import SwiftUI

struct SearchView: View {
    @Bindable var store: StoreOf<SearchFeature>

    private var isAsking: Bool { !store.query.trim().isEmpty }

    var body: some View {
        ScrollView {
            if isAsking {
                LoadedView(state: store.movies) {
                    store.send(.reload)
                } content: { movies in
                    if movies.isEmpty {
                        EmptyMessage(text: "Ничего не нашлось", symbol: "magnifyingglass")
                    } else {
                        PosterGrid(movies: movies, pagination: store.paginationState) { store.send(.loadMore) }
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: Metrics.rowGap) {
                    if !store.recent.isEmpty {
                        ScrollView(.horizontal) {
                            HStack(spacing: 20) {
                                ForEach(store.recent, id: \.self) { query in
                                    Button(query) { store.send(.recentTapped(query)) }
                                        .contextMenu {
                                            Button("Убрать", role: .destructive) { store.send(.recentRemoved(query)) }
                                            Button("Очистить недавние запросы", role: .destructive) { store.send(.recentCleared) }
                                        }
                                }
                                Button("Очистить", systemImage: "xmark") { store.send(.recentCleared) }
                            }
                        }
                        .scrollClipDisabled()
                        .font(.caption)
                        .lineLimit(1)
                        .focusSection()
                    }
                    if let popular = store.popular.data, !popular.isEmpty {
                        ShelfRow(title: "Популярно сейчас", items: popular) { PosterCard(movie: $0).posterMenu($0) }
                    }
                }
            }
        }
        .scrollClipDisabled()
        .searchable(text: $store.query, prompt: "Фильм, сериал, актёр")
        .onAppear { store.send(.onAppear) }
        // A search that led somewhere: a result was opened.
        .environment(\.openRoute, opening)
    }

    @Environment(\.openRoute) private var openRoute

    private var opening: OpenRoute {
        OpenRoute(id: ObjectIdentifier(store)) { [openRoute, store] route in
            store.send(.resultOpened)
            openRoute(route)
        }
    }
}
