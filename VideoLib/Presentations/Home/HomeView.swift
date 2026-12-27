import ComposableArchitecture
import SwiftUI

struct HomeView: View {
    let store: StoreOf<HomeFeature>
    let library: StoreOf<WatchingLaterFeature>

    @State private var isBelowFold = false
    /// How far the page's content starts from the top of the screen.
    @State private var topInset: CGFloat = 0

    private var slide: HomeFeature.HeroSlide? {
        store.slides.indices.contains(store.heroIndex) ? store.slides[store.heroIndex] : nil
    }

    private var art: String? {
        slide.map { $0.details.hposter.isEmpty ? $0.details.poster : $0.details.hposter }
    }

    var body: some View {
        LoadedView(state: store.categories) {
            store.send(.reload)
        } content: { categories in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Metrics.rowGap) {
                    if let slide {
                        // Down to the dots, so that with the first shelf in focus the buttons and the dots stay in sight.
                        ArtHeader(height: 0.84) { isVisible in
                            withAnimation { isBelowFold = !isVisible }
                            store.send(.heroVisible(isVisible))
                        } content: {
                            HeroBanner(slide: slide, hasNext: store.slides.count > 1, hasPrevious: store.heroIndex > 0) { store.send(.heroTurned($0)) }
                                .padding(.bottom, 90)
                        }
                        .overlay(alignment: .bottom) {
                            if store.slides.count > 1 {
                                HeroDots(count: store.slides.count, index: store.heroIndex, isTurning: !store.heroHidden)
                            }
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
                .background(alignment: .top) {
                    if let slide {
                        HeroArt(art: art, topInset: topInset)
                            .id(slide.id)
                            .transition(.asymmetric(
                                // By the picture's own width: the next one follows right behind.
                                insertion: .offset(x: store.isHeroBack ? -ArtPicture.size.width : ArtPicture.size.width),
                                removal: .offset(x: store.isHeroBack ? ArtPicture.size.width : -ArtPicture.size.width)
                            ).combined(with: .opacity))
                    }
                }
            }
            .scrollClipDisabled()
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentInsets.top } action: { _, inset in topInset = inset }
        }
        .background {
            if let slide {
                ArtBackdrop(art: art, colors: slide.details.poster, isBelowFold: isBelowFold, hasPicture: false)
                    .id(slide.id)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.8), value: slide?.id)
        .onAppear { store.send(.onAppear) }
    }
}

/// The banner's picture: a part of the page, so it scrolls away with the banner and leaves only its colours behind the
/// shelves (see `ArtBackdrop`).
private struct HeroArt: View {
    let art: String?
    let topInset: CGFloat

    var body: some View {
        // From edge to edge of the screen, past the page's own margins.
        GeometryReader { page in
            let edge = page.frame(in: .global).minX
            // At once: it's moving in already.
            ArtPicture(art: art, fade: nil)
                // Down to the foot of the screen, so that it's plain to see how the banner leaves.
                .mask {
                    LinearGradient(stops: [.init(color: .black, location: 0.75), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom)
                }
                .frame(width: page.size.width + edge * 2, alignment: .trailing)
                .offset(x: -edge, y: -topInset)
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

/// Which of the banner's slides is shown, as in the TV app: its dot is long and fills up until the next one's turn.
private struct HeroDots: View {
    let count: Int
    let index: Int
    /// Off screen the banner stands still, and its turn starts over when it's back.
    let isTurning: Bool

    var body: some View {
        HStack(spacing: 12) {
            ForEach(0 ..< count, id: \.self) { dot in
                if dot == index {
                    Turn(isTurning: isTurning).id(isTurning)
                } else {
                    Circle().fill(.white.opacity(0.5)).frame(width: 10, height: 10)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(.black.opacity(0.35), in: .capsule)
        .accessibilityElement()
        .accessibilityLabel(Text(verbatim: "Слайд \(index + 1) из \(count)"))
    }

    private struct Turn: View {
        let isTurning: Bool
        @State private var isFull = false

        var body: some View {
            Capsule()
                .fill(.white.opacity(0.5))
                .frame(width: 32, height: 10)
                .overlay(alignment: .leading) {
                    Capsule().fill(.white).frame(width: isFull ? 32 : 10)
                }
                .onAppear {
                    guard isTurning else { return }
                    withAnimation(.linear(duration: HomeFeature.heroTurn)) { isFull = true }
                }
        }
    }
}

/// The trend on show: its name and facts over its art, which the page draws behind everything.
private struct HeroBanner: View {
    let slide: HomeFeature.HeroSlide
    let hasNext: Bool
    let hasPrevious: Bool
    /// 1: to the next slide, -1: to the one before.
    let turn: (Int) -> Void

    /// `before` and `after` stand at the ends of the buttons, unseen: a move past the last button turns the banner. Before the
    /// first slide there's none, and the way left goes to the menu.
    private enum Spot { case before, watch, about, after }

    private static let endWidth: CGFloat = 2

    @FocusState private var focus: Spot?
    @Environment(\.openRoute) private var openRoute

    private var movie: MovieSimple {
        MovieSimple(movieId: slide.details.movieId, name: slide.details.nameRussian, poster: slide.details.poster)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 30) {
            // The one leaving and the one coming in the same place.
            ZStack(alignment: .bottomLeading) {
                words
                    .id(slide.id)
                    // Once the picture has moved in.
                    .transition(.asymmetric(
                        insertion: .opacity.animation(.easeOut(duration: 0.4).delay(0.5)),
                        removal: .opacity.animation(.easeIn(duration: 0.2))
                    ))
            }
            HStack(spacing: 24) {
                HStack(spacing: 0) {
                    if hasPrevious { end(.before) }
                    Button {
                        openRoute(.watch(movie))
                    } label: {
                        Label("Смотреть", systemImage: "play.fill").bold()
                    }
                    .buttonBorderShape(.capsule)
                    .focused($focus, equals: .watch)
                }
                // Under the words on every slide, with the unseen end before it or not.
                .padding(.leading, hasPrevious ? -Self.endWidth : 0)
                Button {
                    openRoute(.details(movie))
                } label: {
                    Label("Подробнее", systemImage: "info").labelStyle(.iconOnly)
                }
                .buttonBorderShape(.circle)
                .focused($focus, equals: .about)
                if hasNext {
                    // Only a sign that there's more to the right.
                    Image(systemName: "chevron.right")
                        .font(.callout.bold())
                        .accessibilityHidden(true)
                    end(.after)
                }
            }
            .onChange(of: focus) { old, new in
                switch new {
                case .before:
                    focus = .watch
                    if old == .watch { turn(-1) }
                case .after:
                    // Back on the button it came from: one more move turns to the next.
                    focus = .about
                    if old == .about { turn(1) }
                default: break
                }
            }
        }
    }

    private func end(_ spot: Spot) -> some View {
        Color.clear
            .frame(width: Self.endWidth, height: 60)
            .focusable()
            .focused($focus, equals: spot)
            .accessibilityHidden(true)
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(verbatim: slide.kicker)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            Text(verbatim: slide.details.nameRussian)
                .font(.title.bold())
                .lineLimit(2)
            FactsLine(details: slide.details)
            Text(verbatim: slide.details.description)
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(3)
                .frame(maxWidth: 700, alignment: .leading)
        }
    }
}
