import ComposableArchitecture
import SwiftUI

struct HomeView: View {
    let store: StoreOf<HomeFeature>
    let library: StoreOf<WatchingLaterFeature>

    @State private var isBelowFold = false

    private var slide: HomeFeature.HeroSlide? {
        store.slides.indices.contains(store.heroIndex) ? store.slides[store.heroIndex] : nil
    }

    var body: some View {
        LoadedView(state: store.categories) {
            store.send(.reload)
        } content: { categories in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Metrics.rowGap) {
                    if let slide {
                        ArtHeader { isVisible in
                            withAnimation { isBelowFold = !isVisible }
                            store.send(.heroVisible(isVisible))
                        } content: {
                            HeroBanner(slide: slide)
                        }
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
        .background {
            if let slide {
                ArtBackdrop(art: slide.details.hposter.isEmpty ? slide.details.poster : slide.details.hposter, colors: slide.details.poster, isBelowFold: isBelowFold)
                    .id(slide.id)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.8), value: slide?.id)
        .onAppear { store.send(.onAppear) }
    }
}

/// The trend on show: its name and facts over its art, which the page draws behind everything.
private struct HeroBanner: View {
    let slide: HomeFeature.HeroSlide

    @Environment(\.openRoute) private var openRoute

    private var movie: MovieSimple {
        MovieSimple(movieId: slide.details.movieId, name: slide.details.nameRussian, poster: slide.details.poster)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(verbatim: slide.kicker)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            Text(verbatim: slide.details.nameRussian)
                .font(.title.bold())
                .lineLimit(2)
            Text(verbatim: slide.details.factsLine)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
            Text(verbatim: slide.details.description)
                .font(.callout)
                .lineLimit(3)
        }
        .id(slide.id)
        .transition(.opacity)
        HStack(spacing: 24) {
            Button {
                openRoute(.watch(movie))
            } label: {
                Label("Смотреть", systemImage: "play.fill").bold()
            }
            Button("Подробнее") { openRoute(.details(movie)) }
        }
        .padding(.top, 12)
    }
}
