import ComposableArchitecture
import SwiftUI

/// A section of the catalogue: its genres and «лучшие» by genre and year, then all its titles.
struct CatalogView: View {
    let store: StoreOf<CatalogFeature>
    let section: CatalogSection

    var body: some View {
        if let page = store.scope(state: \.pages[id: section], action: \.pages[id: section]) {
            ListView(store: page.scope(state: \.list, action: \.list)) {
                if let type = store.state.type(for: section) { GenresMenu(type: type) }
            }
            .onAppear { store.send(.onAppear) }
        }
    }
}

private struct GenresMenu: View {
    let type: MovieType

    @Environment(\.openRoute) private var openRoute
    @State private var isBestShown = false
    @State private var genre: MovieGenre?

    var body: some View {
        Menu("Жанры") {
            ForEach(type.genres) { genre in
                Button(genre.name) { openRoute(.genre(genre)) }
            }
        }
        if !type.best.genres.isEmpty, !type.best.years.isEmpty {
            Menu(type.best.name) {
                ForEach(type.best.genres) { genre in
                    Button(genre.name) {
                        self.genre = genre
                        isBestShown = true
                    }
                }
            }
            .confirmationDialog(genre?.name ?? "", isPresented: $isBestShown, titleVisibility: .visible, presenting: genre) { genre in
                ForEach(type.best.years) { year in
                    Button(year.name) {
                        openRoute(.list(.init(name: type.name, listId: genre.genreId + (year.year != 0 ? "\(year.year)/" : ""))))
                    }
                }
            }
        }
    }
}
