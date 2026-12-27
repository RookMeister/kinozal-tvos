import ComposableArchitecture
import SwiftUI

struct HomeView: View {
    let store: StoreOf<HomeFeature>
    let library: StoreOf<WatchingLaterFeature>

    var body: some View {
        LoadedView(state: store.categories) {
            store.send(.reload)
        } content: { categories in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Metrics.rowGap) {
                    if store.slides.indices.contains(store.heroIndex) {
                        HeroBanner(slide: store.slides[store.heroIndex])
                            .onAppear { store.send(.heroVisible(true)) }
                            .onDisappear { store.send(.heroVisible(false)) }
                    }
                    if !library.continueWatching.isEmpty {
                        ShelfRow(title: "Продолжить просмотр", items: library.continueWatching) { WatchingCard(movie: $0) }
                    }
                    ForEach(categories) { category in
                        ShelfRow(title: category.title, items: category.movies, all: .category(category.category, category.movies)) {
                            PosterCard(movie: $0)
                        }
                        .onAppear {
                            if category.id == categories.last?.id { store.send(.loadMore()) }
                        }
                    }
                    if store.paginationState == .loading {
                        ProgressView().frame(maxWidth: .infinity)
                    } else if store.paginationState.error != nil {
                        Button("Загрузить ещё") { store.send(.loadMore(reset: true)) }
                            .frame(maxWidth: .infinity)
                    }
                }
            }
            .scrollClipDisabled()
        }
        .onAppear { store.send(.onAppear) }
    }
}

/// The trends, one at a time.
private struct HeroBanner: View {
    let slide: HomeFeature.HeroSlide

    @Environment(\.openRoute) private var openRoute

    private var movie: MovieSimple {
        MovieSimple(movieId: slide.details.movieId, name: slide.details.nameRussian, poster: slide.details.poster)
    }

    var body: some View {
        HStack(alignment: .bottom, spacing: 60) {
            VStack(alignment: .leading, spacing: 20) {
                Text(verbatim: slide.kicker)
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                Text(verbatim: slide.details.nameRussian)
                    .font(.title.bold())
                    .lineLimit(2)
                Text(verbatim: slide.details.factsLine)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(verbatim: slide.details.description)
                    .font(.callout)
                    .lineLimit(4)
                HStack(spacing: 30) {
                    Button {
                        openRoute(.watch(movie))
                    } label: {
                        Label("Смотреть", systemImage: "play.fill")
                    }
                    Button("Подробнее") { openRoute(.details(movie)) }
                }
                .padding(.top, 10)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            SiteImage(url: slide.details.hposter.isEmpty ? slide.details.poster : slide.details.hposter, size: CGSize(width: 380, height: 560))
                .clipShape(.rect(cornerRadius: 20))
                .accessibilityHidden(true)
                .id(slide.id)
                .transition(.opacity)
        }
        .frame(height: 600)
        .focusSection()
    }
}
