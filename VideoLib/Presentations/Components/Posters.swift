import Defaults
import Kingfisher
import SwiftUI

/// Opens a title, list or person on the stack. Set by `RootView` for everything inside it. Equal by the store it goes to:
/// a changed environment value would redraw every card on screen.
struct OpenRoute: Sendable, Equatable {
    let id: ObjectIdentifier?
    let open: @MainActor @Sendable (Destinations) -> Void

    @MainActor func callAsFunction(_ route: Destinations) { open(route) }

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }
}

extension EnvironmentValues {
    @Entry var openRoute = OpenRoute(id: nil) { _ in }
    /// Where the posters and the pages they grow into find each other.
    @Entry var posterSpace: Namespace.ID?
}

/// The posters pressed so far: a page opened from one grows out of it, and shrinks back on the way out. A page opened by a
/// button or a line of a list has nothing to grow from.
@MainActor
enum PosterGrowth {
    private static var pressed: Set<UUID> = []

    static func press(_ poster: UUID) { pressed.insert(poster) }
    static func wasPressed(_ poster: UUID) -> Bool { pressed.contains(poster) }
}

extension View {
    @ViewBuilder
    func posterSource(_ id: UUID, in space: Namespace.ID?) -> some View {
        if let space {
            matchedTransitionSource(id: id, in: space) { $0.clipShape(.rect(cornerRadius: Metrics.corner)) }
        } else {
            self
        }
    }

    @ViewBuilder
    func grownFromPoster(_ id: UUID?, in space: Namespace.ID) -> some View {
        if let id, PosterGrowth.wasPressed(id) {
            navigationTransition(.zoom(sourceID: id, in: space))
        } else {
            self
        }
    }
}

/// The app's orange, `Color(.accent)`, is for bars and symbols. It isn't the project's accent colour: that would paint every
/// button's words, and in the system's dialogs make the chosen line unreadable.
enum Metrics {
    /// Seven in a row: the site's thumbnails are small, and any larger they look soft.
    static let poster = CGSize(width: 216, height: 324)
    static let corner: CGFloat = 12
    static let gap: CGFloat = 40
    static let rowGap: CGFloat = 50
    /// Between a grid's rows: a poster in focus grows and moves its name down, and must stay clear of the row under it.
    static let gridGap: CGFloat = 80
    static let columns = [GridItem(.adaptive(minimum: poster.width), spacing: gap, alignment: .top)]
}

/// A picture of the site's, decoded at the size it's drawn: an Apple TV has little memory.
struct SiteImage: View {
    let url: String?
    /// Shown when `url` doesn't load.
    var fallback: String?
    let size: CGSize
    var alignment: Alignment = .center
    var placeholder: Color = .gray.opacity(0.25)
    /// Comes up this slowly, from the cache too; nil: quickly, and only when it's just downloaded.
    var fade: Double?

    @Environment(\.displayScale) private var scale

    var body: some View {
        KFImage(url.flatMap { URL(string: $0) })
            .setProcessor(DownsamplingImageProcessor(size: CGSize(width: size.width * scale, height: size.height * scale)))
            .alternativeSources([fallback.flatMap { URL(string: $0) }, PictureServer.twin(of: url)].compactMap { $0.map { .network($0) } })
            .onSuccess { PictureServer.answered($0.source.url) }
            .cacheOriginalImage()
            // Two connections for all: the posters on screen go before those scrolled past. Not cancelled, as that may close the
            // connection, and it's new ones that get cut off (see `SitePace`).
            .reducePriorityOnDisappear(true)
            .placeholder { placeholder }
            .fade(duration: fade ?? 0.2)
            .forceTransition(fade != nil)
            .resizable()
            .scaledToFill()
            .frame(width: size.width, height: size.height, alignment: alignment)
            .clipped()
    }
}

/// The site keeps its pictures on several servers, and a provider may not let through to some of them: a picture that didn't
/// load is looked for under the same path on the server that answered last.
@MainActor
private enum PictureServer {
    private static let key = Defaults.Key<String?>("picture_server", default: nil)

    static func answered(_ url: URL?) {
        if let host = url?.host(), Defaults[key] != host { Defaults[key] = host }
    }

    static func twin(of url: String?) -> URL? {
        guard let url, let host = Defaults[key], var parts = URLComponents(string: url), parts.host != nil, parts.host != host else { return nil }
        parts.host = host
        return parts.url
    }
}

/// A poster with its name: pressed, it opens the title's page; Play/Pause starts the title.
struct PosterCard: View {
    let movie: MovieSimple
    /// Under the name: the season and episode, what's left.
    var note: String?
    /// How far in (0…1): a bar at the poster's foot.
    var progress: Double?
    /// On the poster itself, at its foot: the episode you're on, how many are left.
    var place: [String] = []
    var isDimmed = false

    /// The card's own: the title may be on several shelves, and `movie.id` may be new each time.
    @State private var id = UUID()
    @Environment(\.openRoute) private var openRoute
    @Environment(\.posterSpace) private var posterSpace

    /// The title with this card's own `id`.
    private var carded: MovieSimple {
        MovieSimple(movieId: movie.movieId, name: movie.name, details: movie.details, poster: movie.poster, cat: movie.cat, info: movie.info, id: id)
    }

    var body: some View {
        Button {
            PosterGrowth.press(id)
            openRoute(.details(carded))
        } label: {
            SiteImage(url: CoverCache.shared[movie.movieId.id] ?? movie.poster, fallback: movie.poster, size: Metrics.poster)
                .overlay(alignment: .bottom) {
                    if progress != nil || !place.isEmpty {
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(place, id: \.self) { line in
                                Text(verbatim: line)
                                    .font(.caption2.weight(line == place.first ? .bold : .medium))
                                    .foregroundStyle(.white.opacity(line == place.first ? 1 : 0.8))
                                    .lineLimit(2)
                            }
                            if let progress {
                                ProgressView(value: progress)
                                    .tint(Color(.accent))
                                    .padding(.top, 6)
                            }
                        }
                        .padding(12)
                        .padding(.top, place.isEmpty ? 0 : 50)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        // Dark enough under the words for a white poster.
                        .background(LinearGradient(colors: place.isEmpty ? [.clear, .black.opacity(0.85)] : [.clear, .black.opacity(0.7), .black.opacity(0.9)], startPoint: .top, endPoint: .bottom))
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if let rating = movie.cat?.rating {
                        Text(verbatim: String(format: "%.1f", rating))
                            .font(.caption2.bold())
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            // Not a material: that's a blur for every poster of the page.
                            .background(.black.opacity(0.6), in: .capsule)
                            .padding(10)
                    }
                }
                .opacity(isDimmed ? 0.55 : 1)
                .clipShape(.rect(cornerRadius: Metrics.corner))
                .posterSource(id, in: posterSpace)
                // The rating and the bar lift with the poster.
                .hoverEffect(.highlight)
            VStack(spacing: 4) {
                Text(verbatim: movie.name ?? "")
                    .font(.caption.weight(.medium))
                    .lineLimit(1)
                if let note = note ?? movie.info?.title ?? movie.details, !note.isEmpty {
                    Text(verbatim: note)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
            .multilineTextAlignment(.center)
            .frame(width: Metrics.poster.width)
        }
        .buttonStyle(.borderless)
        .onPlayPauseCommand {
            PosterGrowth.press(id)
            openRoute(.watch(carded))
        }
        // Without the title's number there's no page to open.
        .disabled(movie.movieId.id == nil)
    }
}

/// What holding a poster down offers: the same first lines everywhere, then what the page adds of its own.
private struct PosterMenu<More: View>: ViewModifier {
    let movie: MovieSimple
    @ViewBuilder let more: () -> More

    @Environment(\.openRoute) private var openRoute

    func body(content: Content) -> some View {
        content.contextMenu {
            Button("Смотреть", systemImage: "play") { openRoute(.watch(movie)) }
            Button("Открыть страницу", systemImage: "info.circle") { openRoute(.details(movie)) }
            more()
        }
    }
}

extension View {
    func posterMenu(_ movie: MovieSimple) -> some View {
        modifier(PosterMenu(movie: movie) { EmptyView() })
    }

    func posterMenu<More: View>(_ movie: MovieSimple, @ViewBuilder more: @escaping () -> More) -> some View {
        modifier(PosterMenu(movie: movie, more: more))
    }
}

/// A titled row that scrolls sideways.
struct ShelfRow<Items: RandomAccessCollection, Card: View>: View where Items.Element: Identifiable {
    let title: String
    let items: Items
    /// «Все» after the last card.
    var all: Destinations?
    @ViewBuilder let card: (Items.Element) -> Card

    @Environment(\.openRoute) private var openRoute

    var body: some View {
        // Room for a poster to grow in when it's focused.
        VStack(alignment: .leading, spacing: 36) {
            Text(verbatim: title)
                .font(.headline)
                .foregroundStyle(.secondary)
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: Metrics.gap) {
                    ForEach(items) { card($0) }
                    if let all {
                        Button {
                            openRoute(all)
                        } label: {
                            Label("Все", systemImage: "chevron.right")
                                .frame(width: Metrics.poster.width, height: Metrics.poster.height)
                        }
                        .buttonStyle(.card)
                    }
                }
            }
            .scrollClipDisabled()
        }
        .focusSection()
    }
}

/// Titles in a grid; near its end the next page is asked for.
struct PosterGrid: View {
    let movies: [MovieSimple]
    var pagination: DataPaginationState = .idle
    var loadMore: () -> Void = {}

    var body: some View {
        LazyVGrid(columns: Metrics.columns, spacing: Metrics.gridGap) {
            ForEach(movies) { movie in
                PosterCard(movie: movie)
                    .posterMenu(movie)
                    .onAppear {
                        if pagination == .idle, movies.suffix(12).contains(where: { $0.id == movie.id }) { loadMore() }
                    }
            }
        }
        NextPageFooter(pagination: pagination, retry: loadMore)
    }
}
