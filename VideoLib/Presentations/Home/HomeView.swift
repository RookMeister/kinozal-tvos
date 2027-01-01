import ComposableArchitecture
import SwiftUI

struct HomeView: View {
    let store: StoreOf<HomeFeature>
    let library: StoreOf<WatchingLaterFeature>

    /// How far the page's content starts from the top of the screen.
    @State private var topInset: CGFloat = 0
    @State private var headerHeight: CGFloat = 0

    // The banner's parts read its turn by themselves: read here, each slide would have all the shelves gone through again.
    var body: some View {
        LoadedView(state: store.shelves, retry: { store.send(.reload) }, placeholder: AnyView(HomePlaceholder())) { categories in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Metrics.rowGap) {
                    if !store.slides.isEmpty {
                        HeroHeader(store: store)
                            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { headerHeight = $0 }
                    }
                    if !library.continueWatching.isEmpty {
                        ShelfRow(title: "Продолжить просмотр", items: library.continueWatching) { movie in
                            WatchingCard(movie: movie)
                                .posterMenu(movie.simple) { LibraryMenu(store: library, movie: movie) }
                        }
                    }
                    ForEach(categories) { category in
                        ShelfRow(title: category.title, items: category.movies, all: .category(category.category, category.movies)) {
                            PosterCard(movie: $0).posterMenu($0)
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
                            // The whole width takes the focus coming down from any poster.
                            .focusSection()
                    }
                }
                .background(alignment: .top) {
                    if !store.slides.isEmpty { HeroStage(store: store, topInset: topInset, headerHeight: headerHeight) }
                }
            }
            .scrollClipDisabled()
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentInsets.top } action: { _, inset in topInset = inset }
        }
        .background { HeroBackdrop(store: store) }
        .onAppear { store.send(.onAppear) }
    }
}

/// Where the banner's words and the first shelf will be: the very first launch has nothing to show yet.
private struct HomePlaceholder: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            Spacer()
            bar(width: 620, height: 64)
            bar(width: 420, height: 28)
            bar(width: 760, height: 28)
            bar(width: 260, height: 66)
                .padding(.bottom, 60)
            bar(width: 240, height: 34)
            HStack(spacing: Metrics.gap) {
                ForEach(0 ..< 7, id: \.self) { _ in bar(width: Metrics.poster.width, height: Metrics.poster.height) }
            }
            // Only its top shows, as the shelf's does.
            .frame(height: 100, alignment: .top)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement()
        .accessibilityLabel(Text(verbatim: "Загрузка"))
    }

    private func bar(width: CGFloat, height: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: Metrics.corner)
            .fill(.white.opacity(0.1))
            .frame(width: width, height: height)
    }
}

private extension HomeFeature.State {
    var slide: HomeFeature.HeroSlide? { slides.indices.contains(heroIndex) ? slides[heroIndex] : nil }
}

/// The banner's words, buttons and dots.
private struct HeroHeader: View {
    let store: StoreOf<HomeFeature>

    var body: some View {
        // Down to the dots, so that with the first shelf in focus the buttons and the dots stay in sight.
        ArtHeader(height: 0.86) { store.send(.heroVisible($0)) } content: {
            if let slide = store.slide {
                HeroBanner(slide: slide, hasNext: store.slides.count > 1, hasPrevious: store.heroIndex > 0) { store.send(.heroTurned($0)) }
                    .padding(.bottom, 110)
            }
        }
        .overlay(alignment: .bottom) {
            if store.slides.count > 1 {
                HeroDots(count: store.slides.count, index: store.heroIndex, isTurning: !store.heroHidden)
                    // Off the banner's edge, which is right here once the shelves are off it.
                    .padding(.bottom, 36)
            }
        }
    }
}

/// The banner's slides, as in the TV app: each fills the screen, and the next one comes in right behind the one leaving. A part
/// of the page, so they scroll away with it. All of them are here at once, so the next is ready when its turn comes.
private struct HeroStage: View {
    let store: StoreOf<HomeFeature>
    let topInset: CGFloat
    let headerHeight: CGFloat

    /// A little past the foot of the screen.
    private static let height = ArtPicture.size.height

    @Environment(\.displayScale) private var scale

    var body: some View {
        // From edge to edge of the screen, past the page's own margins.
        GeometryReader { page in
            let edge = page.frame(in: .global).minX
            let width = page.size.width + edge * 2
            ZStack(alignment: .topLeading) {
                ForEach(Array(store.slides.enumerated()), id: \.element.id) { index, slide in
                    let place = place(of: index)
                    // Only the one coming and the one leaving move; another going round to the far side isn't seen.
                    let isMoving = place == 0 || place == (store.isHeroBack ? 1 : -1)
                    // The picture itself goes a little slower than its slide.
                    picture(slide, shift: CGFloat(place) * width * -0.25)
                        .frame(width: width, height: Self.height)
                        .clipped()
                        .offset(x: CGFloat(place) * width)
                        .animation(isMoving ? .timingCurve(0.4, 0, 0.1, 1, duration: 0.75) : nil, value: store.heroIndex)
                }
            }
            // The first shelf lies on the banner's foot, and comes off it once the page is scrolled: the banner then ends right
            // above the shelf, and under it is the plain background.
            .offset(x: -edge, y: -topInset - (store.heroHidden ? Self.height - topInset - headerHeight : 0))
            .animation(.smooth(duration: 0.5), value: store.heroHidden)
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    /// 0: on screen, 1: at its right, -1: at its left.
    private func place(of index: Int) -> Int {
        let count = store.slides.count
        let ahead = (index - store.heroIndex + count) % count
        if count == 2, ahead == 1 { return store.isHeroBack ? 1 : -1 }
        return ahead == count - 1 && ahead > 0 ? -1 : ahead
    }

    private func picture(_ slide: HomeFeature.HeroSlide, shift: CGFloat) -> some View {
        ZStack(alignment: .topTrailing) {
            HeroPicture(url: slide.details.poster, processor: HeroPictures.colors)
            HeroPicture(url: slide.details.hposter.isEmpty ? slide.details.poster : slide.details.hposter, processor: HeroPictures.art(scale: scale))
                .frame(width: ArtPicture.size.width, height: ArtPicture.size.height)
                .offset(x: shift)
        }
    }
}

/// Under the shelves: calm, in the colours of the slide on show.
private struct HeroBackdrop: View {
    let store: StoreOf<HomeFeature>

    var body: some View {
        ZStack {
            Color(white: 0.08)
            if let slide = store.slide {
                HeroPicture(url: slide.details.poster, processor: HeroPictures.colors)
                    .opacity(0.45)
                    .id(slide.id)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.6), value: store.heroIndex)
        .ignoresSafeArea()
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

/// Where the banner's buttons end: a move from the last of them comes here and is refused, so the button keeps the focus and
/// stays still while the banner turns.
private struct HeroEnd: UIViewRepresentable {
    static let width: CGFloat = 2

    /// The button next to it is in focus. From anywhere else, as from the shelf below, there's nothing here to come to.
    let isOpen: Bool
    let isSilent: () -> Bool
    let entered: () -> Void

    func makeUIView(context _: Context) -> Spot { Spot() }

    func updateUIView(_ spot: Spot, context _: Context) {
        spot.isOpen = isOpen
        spot.isSilent = isSilent
        spot.entered = entered
    }

    final class Spot: UIView {
        var isOpen = false
        var isSilent: () -> Bool = { false }
        var entered: () -> Void = {}

        override var canBecomeFocused: Bool { isOpen }

        override func shouldUpdateFocus(in context: UIFocusUpdateContext) -> Bool {
            guard context.nextFocusedView === self else { return super.shouldUpdateFocus(in: context) }
            Task { entered() }
            return false
        }

        // Should the focus get here all the same, it's handed back.
        override func soundIdentifierForFocusUpdate(in _: UIFocusUpdateContext) -> UIFocusSoundIdentifier? {
            isSilent() ? UIFocusSoundIdentifier.none : .default
        }

        override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
            super.didUpdateFocus(in: context, with: coordinator)
            guard context.nextFocusedView === self else { return }
            // Not in the middle of the system's own move.
            Task { entered() }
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

    /// At the ends of the buttons there's a `HeroEnd`, unseen: a move past the last button turns the banner. Before the
    /// first slide there's none, and the way left goes to the menu.
    private enum Spot { case watch, about }

    @FocusState private var focus: Spot?
    /// One swipe is one slide: what's left of it, still going, would turn another.
    @State private var turnedAt = Date.distantPast
    /// What was here until the banner turned by itself: pressed that very moment, the button still means it.
    @State private var replaced: (slide: HomeFeature.HeroSlide, at: Date)?
    @Environment(\.openRoute) private var openRoute

    private var movie: MovieSimple {
        let slide = replaced.flatMap { Date.now.timeIntervalSince($0.at) < 1 ? $0.slide : nil } ?? slide
        return MovieSimple(movieId: slide.details.movieId, name: slide.details.nameRussian, poster: slide.details.poster)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 30) {
            // The one leaving and the one coming in the same place.
            ZStack(alignment: .bottomLeading) {
                words
                    .id(slide.id)
                    // Once the picture has moved in.
                    .transition(.asymmetric(
                        insertion: .opacity.animation(.easeOut(duration: 0.35).delay(0.45)),
                        removal: .opacity.animation(.easeIn(duration: 0.15))
                    ))
            }
            .animation(.smooth(duration: 0.5), value: slide.id)
            HStack(spacing: 24) {
                HStack(spacing: 0) {
                    if hasPrevious {
                        end(of: .watch) {
                            focus = .watch
                            turnOnce(-1)
                        }
                    }
                    Button {
                        openRoute(.watch(movie))
                    } label: {
                        Label("Смотреть", systemImage: "play.fill").bold()
                    }
                    .buttonBorderShape(.capsule)
                    .focused($focus, equals: .watch)
                }
                // Under the words on every slide, with the unseen end before it or not.
                .padding(.leading, hasPrevious ? -HeroEnd.width : 0)
                Button {
                    openRoute(.details(movie))
                } label: {
                    Label("Подробнее", systemImage: "info").roundIcon()
                }
                .buttonBorderShape(.circle)
                .focused($focus, equals: .about)
                if hasNext {
                    // Only a sign that there's more to the right.
                    Image(systemName: "chevron.right")
                        .font(.callout.bold())
                        .accessibilityHidden(true)
                    end(of: .about) {
                        focus = .about
                        turnOnce(1)
                    }
                }
            }
            .task { await LaunchFocus.take(isLast: true, isThere: { focus == .watch }, focus: { focus = .watch }) }
            .onChange(of: slide) { old, _ in
                replaced = isTurning ? nil : (old, .now)
            }
        }
    }

    private func turnOnce(_ step: Int) {
        guard !isTurning else { return }
        turnedAt = .now
        turn(step)
    }

    /// Just turned with the remote.
    private var isTurning: Bool { Date.now.timeIntervalSince(turnedAt) < 0.6 }

    private func end(of button: Spot, entered: @escaping () -> Void) -> some View {
        HeroEnd(isOpen: focus == button, isSilent: { isTurning }, entered: entered)
            .frame(width: HeroEnd.width, height: 60)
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
