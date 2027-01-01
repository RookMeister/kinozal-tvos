import SwiftUI

/// The title's art behind the page, as in the TV app: sharp at the right, melting into its own colours under the text.
/// Below the fold only the colours stay, so that the shelves read over them.
struct ArtBackdrop: View {
    /// The sharp picture, and the small one, usually loaded already, that its colours are taken from.
    let art: String?
    let colors: String?
    var isBelowFold = false

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black
            // As large as on the shelf: that one is at hand, so the page never opens on black.
            SiteImage(url: colors ?? art, fallback: art, size: Metrics.poster, placeholder: .clear)
                // Blurred while small: the same look for a hundredth of the work.
                .blur(radius: 14, opaque: true)
                // A little past the edges: inside the tabs the page is taller than the screen.
                .scaleEffect(10)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .opacity(0.55)
            ArtPicture(art: art).opacity(isBelowFold ? 0 : 1)
            LinearGradient(stops: [
                .init(color: .black.opacity(0.85), location: 0),
                .init(color: .black.opacity(0.35), location: 0.35),
                .init(color: .clear, location: 0.65),
            ], startPoint: .bottom, endPoint: .top)
            .opacity(isBelowFold ? 0 : 1)
            Color.black.opacity(isBelowFold ? 0.35 : 0)
        }
        .clipped()
        .ignoresSafeArea()
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

/// The sharp picture at the right of the page, melting away towards the text.
struct ArtPicture: View {
    static let size = CGSize(width: 860, height: 1140)

    let art: String?

    var body: some View {
        SiteImage(url: art, size: Self.size, alignment: .top, placeholder: .clear, fade: 0.6)
            .mask {
                LinearGradient(stops: [
                    .init(color: .clear, location: 0),
                    .init(color: .black.opacity(0.5), location: 0.25),
                    .init(color: .black, location: 0.5),
                ], startPoint: .leading, endPoint: .trailing)
            }
    }
}

/// The top of a page with art behind it: the text at the lower left, the first shelf peeking in under it.
struct ArtHeader<Content: View>: View {
    var height = 0.78
    /// Tells when more than half of it is scrolled away.
    let visible: (Bool) -> Void
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 18) { content }
            .frame(maxWidth: 900, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .containerRelativeFrame(.vertical, alignment: .bottomLeading) { length, _ in length * height }
            // The whole width takes the focus coming up from the shelves, and hands it to a button.
            .focusSection()
            .onScrollVisibilityChange(visible)
    }
}

/// The year, the countries, the genres, the ratings: the ratings go under the rest when it's all too long for a line.
struct FactsLine: View {
    let details: MovieDetailed

    var body: some View {
        let (facts, ratings) = (details.factsLine, details.ratingsLine)
        ViewThatFits(in: .horizontal) {
            Text(verbatim: [facts, ratings].filter { !$0.isEmpty }.joined(separator: " · "))
                .lineLimit(1)
            VStack(alignment: .leading, spacing: 6) {
                Text(verbatim: facts).lineLimit(2)
                if !ratings.isEmpty { Text(verbatim: ratings).lineLimit(1) }
            }
        }
        .font(.caption.weight(.medium))
        .foregroundStyle(.secondary)
    }
}
