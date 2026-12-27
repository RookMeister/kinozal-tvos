import SwiftUI

/// The title's art behind the page, as in the TV app: sharp at the right, melting into its own colours under the text.
/// Below the fold it dims, so that the shelves read over it.
struct ArtBackdrop: View {
    /// The sharp picture, and the small one, usually loaded already, that its colours are taken from.
    let art: String?
    let colors: String?
    var isBelowFold = false

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black
            SiteImage(url: colors ?? art, fallback: art, size: CGSize(width: 192, height: 108), placeholder: .clear)
                // Blurred while small: the same look for a hundredth of the work.
                .blur(radius: 14, opaque: true)
                // A little past the edges: inside the tabs the page is taller than the screen.
                .scaleEffect(11.5)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .opacity(0.55)
            SiteImage(url: art, size: CGSize(width: 860, height: 1140), alignment: .top, placeholder: .clear)
                .mask {
                    LinearGradient(stops: [
                        .init(color: .clear, location: 0),
                        .init(color: .black.opacity(0.5), location: 0.25),
                        .init(color: .black, location: 0.5),
                    ], startPoint: .leading, endPoint: .trailing)
                }
            LinearGradient(stops: [
                .init(color: .black.opacity(0.85), location: 0),
                .init(color: .black.opacity(0.35), location: 0.35),
                .init(color: .clear, location: 0.65),
            ], startPoint: .bottom, endPoint: .top)
            Color.black.opacity(isBelowFold ? 0.7 : 0)
        }
        .clipped()
        .ignoresSafeArea()
        .accessibilityHidden(true)
        .allowsHitTesting(false)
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

/// The year, the countries, the genres, the ratings: in one line, a little smaller when it's long.
struct FactsLine: View {
    let details: MovieDetailed

    var body: some View {
        Text(verbatim: details.factsLine)
            .font(.caption.weight(.medium))
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .minimumScaleFactor(0.75)
    }
}
