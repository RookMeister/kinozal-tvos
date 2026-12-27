import ComposableArchitecture
import SwiftUI

/// Titles of a section, genre, country, collection or list.
struct ListView<Header: View>: View {
    @Bindable var store: StoreOf<ListFeature>
    /// Beside the filters.
    @ViewBuilder let header: () -> Header

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Metrics.rowGap) {
                Text(verbatim: store.title)
                    .font(.title2.bold())
                HStack(spacing: 30) {
                    header()
                    if !store.filters.isEmpty {
                        Picker("Порядок", selection: $store.filter) {
                            ForEach(store.filters) { Text($0.rawValue).tag($0) }
                        }
                    }
                    if store.isCategory || store.isCountry, store.hasFilters {
                        Picker("Что", selection: $store.filterGenre) {
                            ForEach(Genres.allCases) { Text($0.rawValue).tag($0) }
                        }
                    }
                }
                .pickerStyle(.menu)
                .focusSection()

                LoadedView(state: store.movies) {
                    store.send(.reload)
                } content: { movies in
                    if movies.isEmpty {
                        EmptyMessage(text: "Здесь пока ничего нет", symbol: "film.stack")
                    } else {
                        PosterGrid(movies: movies, pagination: store.paginationState) { store.send(.loadMore) }
                            .focusSection()
                    }
                }
            }
        }
        .scrollClipDisabled()
        .onAppear { store.send(.onAppear) }
    }
}

extension ListView where Header == EmptyView {
    init(store: StoreOf<ListFeature>) {
        self.init(store: store) { EmptyView() }
    }
}
