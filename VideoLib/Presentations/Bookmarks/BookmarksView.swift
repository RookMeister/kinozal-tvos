import ComposableArchitecture
import SwiftUI

/// The account's bookmark folders and what's in the chosen one. A folder is renamed or deleted under «Папка», or by
/// holding it down.
struct BookmarksView: View {
    @Bindable var store: StoreOf<BookmarksFeature>
    @State private var deleted: Bookmark?

    var body: some View {
        LoadedView(state: store.bookmarks) {
            store.send(.reloadBookmarks(reset: true))
        } content: { bookmarks in
            ScrollView {
                VStack(alignment: .leading, spacing: Metrics.rowGap) {
                    folders(bookmarks)
                    if store.selectedBookmark == nil {
                        Text(verbatim: "Папок пока нет. Создайте первую.")
                            .foregroundStyle(.secondary)
                    } else {
                        filters
                        LoadedView(state: store.movies) {
                            store.send(.reloadMovies)
                        } content: { movies in
                            if movies.isEmpty {
                                EmptyMessage(text: store.genre == .all ? "В папке пусто" : "В папке такого нет", symbol: "bookmark")
                            } else {
                                grid(movies)
                                NextPageFooter(pagination: store.paginationState) { store.send(.loadMore) }
                            }
                        }
                    }
                }
            }
            .scrollClipDisabled()
        }
        .onAppear { store.send(.onAppear) }
        .alert($store.scope(state: \.alert, action: \.alert))
        .fullScreenCover(item: $store.scope(state: \.destination?.folderName, action: \.destination.folderName)) { store in
            FolderNameView(store: store)
        }
        .confirmationDialog("Удалить папку «\(deleted?.name ?? "")»?", isPresented: isDeleting, titleVisibility: .visible, presenting: deleted) { bookmark in
            Button("Удалить", role: .destructive) { store.send(.deleteBookmark(bookmark)) }
            Button("Отмена", role: .cancel) {}
        } message: { _ in
            Text("Закладки в ней пропадут и на сайте.")
        }
    }

    private var isDeleting: Binding<Bool> {
        Binding { deleted != nil } set: { if !$0 { deleted = nil } }
    }

    private func folders(_ bookmarks: [Bookmark]) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: 24) {
                ForEach(bookmarks) { bookmark in
                    Button {
                        store.selectedBookmark = bookmark.bookmarkId
                    } label: {
                        Label("\(bookmark.name) · \(bookmark.count)", systemImage: store.selectedBookmark == bookmark.bookmarkId ? "folder.fill" : "folder")
                    }
                    .contextMenu { actions(bookmark) }
                }
                Button {
                    store.send(.createTapped)
                } label: {
                    Label("Новая папка", systemImage: "folder.badge.plus")
                }
                if let chosen = bookmarks.first(where: { $0.bookmarkId == store.selectedBookmark }) {
                    Menu {
                        Section("«\(chosen.name)»") { actions(chosen) }
                    } label: {
                        Label("Папка", systemImage: "ellipsis")
                    }
                }
            }
        }
        .scrollClipDisabled()
        .focusSection()
    }

    private var filters: some View {
        HStack(spacing: 30) {
            Picker("Порядок", selection: $store.filter) {
                ForEach(BookmarkFilters.allCases) { Text($0.rawValue).tag($0) }
            }
            Picker("Что", selection: $store.genre) {
                ForEach(Genres.allCases) { Text($0.rawValue).tag($0) }
            }
        }
        .pickerStyle(.menu)
        .focusSection()
    }

    @ViewBuilder
    private func actions(_ bookmark: Bookmark) -> some View {
        Button("Переименовать") { store.send(.renameTapped(bookmark)) }
        Button("Удалить", role: .destructive) { deleted = bookmark }
    }

    private func grid(_ movies: [MovieSimple]) -> some View {
        LazyVGrid(columns: Metrics.columns, spacing: Metrics.gridGap) {
            ForEach(movies) { movie in
                PosterCard(movie: movie)
                    .posterMenu(movie) {
                        if let id = movie.movieId.id {
                            Button("Убрать из папки", role: .destructive) { store.send(.removeMovies([id])) }
                        }
                    }
                    .onAppear {
                        if store.paginationState == .idle, movies.suffix(12).contains(where: { $0.id == movie.id }) { store.send(.loadMore) }
                    }
            }
        }
        .focusSection()
    }
}
